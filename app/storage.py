"""Очередь модерации в SQLite (через aiosqlite).

Почему SQLite: для одного бота и одного канала этого достаточно —
нет отдельного сервера (Redis/Postgres), один файл базы, легко делать бэкап.

Каждое предложение — одна строка в таблице ``suggestions``:

* ``status``: ``pending`` (ждёт модерации) → ``approved`` / ``rejected``;
* ``message_ids`` — JSON-массив ID исходных сообщений пользователя
  (одно одиночное сообщение или несколько — для альбома);
* ``items`` — JSON-массив с сериализованным содержимым каждого сообщения
  (тип, ``file_id``, подпись и её форматирование-сущности и т.д.).
  Именно по нему предложение публикуется в канал;
* ``admin_message_id`` — ID сообщения с кнопками в личке администратора
  (чтобы после решения убрать кнопки и дописать статус).

Решение администратора фиксируется атомарным ``UPDATE ... WHERE status='pending'``:
если админ нажмёт кнопку дважды (или бот обработает дубликат update),
вторая публикация не произойдёт.
"""

from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path

import aiosqlite

STATUS_PENDING = "pending"
STATUS_APPROVED = "approved"
STATUS_REJECTED = "rejected"

_SCHEMA = """
CREATE TABLE IF NOT EXISTS suggestions (
    id                  INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id             INTEGER NOT NULL,
    username            TEXT,
    full_name           TEXT,
    chat_id             INTEGER NOT NULL,
    content_type        TEXT NOT NULL,
    message_ids         TEXT NOT NULL,
    media_group_id      TEXT,
    items               TEXT NOT NULL,
    status              TEXT NOT NULL DEFAULT 'pending'
                        CHECK (status IN ('pending', 'approved', 'rejected')),
    created_at          TEXT NOT NULL DEFAULT (datetime('now')),
    reviewed_by         INTEGER,
    reviewed_at         TEXT,
    admin_message_id    INTEGER,
    admin_content_type  TEXT,
    published_message_ids TEXT
);
CREATE INDEX IF NOT EXISTS idx_suggestions_status
    ON suggestions (status, created_at);
"""


@dataclass(frozen=True)
class Suggestion:
    """Одно предложение пользователя (строка таблицы suggestions)."""

    id: int
    user_id: int
    username: str | None
    full_name: str | None
    chat_id: int
    # content_type первого сообщения либо "media_group" для альбома.
    content_type: str
    message_ids: tuple[int, ...]
    media_group_id: str | None
    # Сериализованные сообщения, см. utils.serialize_message.
    items: tuple[dict, ...]
    status: str
    created_at: str
    admin_message_id: int | None = None
    # Тип сообщения у администратора, к которому прикреплены кнопки:
    # "text"/"photo"/... либо "media_group_control" (отдельное сообщение
    # с кнопками после альбома). Нужно, чтобы аккуратно убрать кнопки
    # и дописать "✅ Опубликовано" именно в то сообщение.
    admin_content_type: str | None = None
    published_message_ids: tuple[int, ...] = ()


def _row_to_suggestion(row: aiosqlite.Row) -> Suggestion:
    return Suggestion(
        id=row["id"],
        user_id=row["user_id"],
        username=row["username"],
        full_name=row["full_name"],
        chat_id=row["chat_id"],
        content_type=row["content_type"],
        message_ids=tuple(json.loads(row["message_ids"])),
        media_group_id=row["media_group_id"],
        items=tuple(json.loads(row["items"])),
        status=row["status"],
        created_at=row["created_at"],
        admin_message_id=row["admin_message_id"],
        admin_content_type=row["admin_content_type"],
        published_message_ids=tuple(json.loads(row["published_message_ids"] or "[]")),
    )


class Storage:
    """Асинхронный доступ к SQLite. На каждое действие — своё соединение:

    соединение создаётся/закрывается в одной корутине, поэтому нет проблем
    с потоками aiosqlite, а для масштаба бота этого более чем достаточно.
    """

    def __init__(self, db_path: str) -> None:
        self._db_path = db_path

    async def init(self) -> None:
        """Создать файл базы и таблицы, если их ещё нет."""
        path = Path(self._db_path)
        if str(path.parent) not in {"", "."}:
            path.parent.mkdir(parents=True, exist_ok=True)
        async with aiosqlite.connect(self._db_path) as db:
            db.row_factory = aiosqlite.Row
            await db.executescript(_SCHEMA)
            await db.commit()

    async def close(self) -> None:
        """Совместимость с внешним жизненным циклом: соединений не держим."""
        return

    async def add_suggestion(
        self,
        *,
        user_id: int,
        username: str | None,
        full_name: str | None,
        chat_id: int,
        content_type: str,
        message_ids: list[int] | tuple[int, ...],
        media_group_id: str | None,
        items: list[dict] | tuple[dict, ...],
    ) -> int:
        """Добавить предложение в очередь, вернуть его ID."""
        async with aiosqlite.connect(self._db_path) as db:
            cursor = await db.execute(
                """
                INSERT INTO suggestions
                    (user_id, username, full_name, chat_id,
                     content_type, message_ids, media_group_id, items)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    user_id,
                    username,
                    full_name,
                    chat_id,
                    content_type,
                    json.dumps(list(message_ids)),
                    media_group_id,
                    json.dumps(list(items)),
                ),
            )
            await db.commit()
            return int(cursor.lastrowid)

    async def get_suggestion(self, suggestion_id: int) -> Suggestion | None:
        async with aiosqlite.connect(self._db_path) as db:
            db.row_factory = aiosqlite.Row
            cursor = await db.execute(
                "SELECT * FROM suggestions WHERE id = ?", (suggestion_id,)
            )
            row = await cursor.fetchone()
        return _row_to_suggestion(row) if row is not None else None

    async def set_admin_message(
        self, suggestion_id: int, admin_message_id: int, admin_content_type: str
    ) -> None:
        """Запомнить, в какое сообщение у админа повешены кнопки."""
        async with aiosqlite.connect(self._db_path) as db:
            await db.execute(
                "UPDATE suggestions SET admin_message_id = ?, "
                "admin_content_type = ? WHERE id = ?",
                (admin_message_id, admin_content_type, suggestion_id),
            )
            await db.commit()

    async def claim_for_review(
        self, suggestion_id: int, new_status: str, reviewed_by: int
    ) -> bool:
        """Атомарно перевести pending → approved/rejected.

        Возвращает True, только если предложение ещё было в очереди
        и именно этот вызов его «забрал». Все повторные вызовы — False.
        """
        if new_status not in {STATUS_APPROVED, STATUS_REJECTED}:
            raise ValueError(f"Недопустимый статус решения: {new_status!r}")
        async with aiosqlite.connect(self._db_path) as db:
            cursor = await db.execute(
                """
                UPDATE suggestions
                SET status = ?, reviewed_by = ?, reviewed_at = datetime('now')
                WHERE id = ? AND status = 'pending'
                """,
                (new_status, reviewed_by, suggestion_id),
            )
            await db.commit()
            return cursor.rowcount == 1

    async def reset_to_pending(self, suggestion_id: int) -> None:
        """Вернуть предложение в очередь (используется, если публикация не удалась)."""
        async with aiosqlite.connect(self._db_path) as db:
            await db.execute(
                """
                UPDATE suggestions
                SET status = 'pending', reviewed_by = NULL, reviewed_at = NULL,
                    published_message_ids = NULL
                WHERE id = ? AND status = 'approved'
                """,
                (suggestion_id,),
            )
            await db.commit()

    async def set_published_message_ids(
        self, suggestion_id: int, message_ids: list[int] | tuple[int, ...]
    ) -> None:
        async with aiosqlite.connect(self._db_path) as db:
            await db.execute(
                "UPDATE suggestions SET published_message_ids = ? WHERE id = ?",
                (json.dumps(list(message_ids)), suggestion_id),
            )
            await db.commit()

    async def count_pending(self) -> int:
        return await self.count_by_status(STATUS_PENDING)

    async def count_by_status(self, status: str) -> int:
        async with aiosqlite.connect(self._db_path) as db:
            cursor = await db.execute(
                "SELECT COUNT(*) AS n FROM suggestions WHERE status = ?", (status,)
            )
            row = await cursor.fetchone()
        return int(row[0]) if row is not None else 0

    async def list_pending(self, limit: int = 10) -> list[Suggestion]:
        """Самые старые pending-предложения (для команды /pending)."""
        async with aiosqlite.connect(self._db_path) as db:
            db.row_factory = aiosqlite.Row
            cursor = await db.execute(
                """
                SELECT * FROM suggestions
                WHERE status = 'pending'
                ORDER BY created_at ASC, id ASC
                LIMIT ?
                """,
                (limit,),
            )
            rows = await cursor.fetchall()
        return [_row_to_suggestion(row) for row in rows]
