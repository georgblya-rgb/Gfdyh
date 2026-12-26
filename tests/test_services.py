"""Интеграционные тесты ModerationService с фейковым Bot (без сети).

FakeBot записывает все вызовы и возвращает объекты с message_id —
так проверяются потоки «прислал → превью админу с кнопками → одобрил →
опубликовано в канал → уведомлён автор» и обратное для отклонения,
включая защиту от двойной публикации и возврат в очередь при ошибке.
"""

from __future__ import annotations

import asyncio
from datetime import datetime, timezone
from types import SimpleNamespace

from aiogram.exceptions import TelegramAPIError
from aiogram.types import Chat, Message, MessageEntity, PhotoSize, User

from app.config import Settings
from app.services import (
    OUTCOME_ALREADY_REVIEWED,
    OUTCOME_APPROVED,
    OUTCOME_PUBLISH_FAILED,
    OUTCOME_REJECTED,
    USER_APPROVED_TEXT,
    MediaGroupBuffer,
    ModerationService,
)
from app.storage import Storage

ADMIN_ID = 999
CHANNEL_ID = -1001234567890
AUTHOR_ID = 111


class _FakeTelegramAPIError(TelegramAPIError):
    """TelegramAPIError без настоящей инициализации (метод/ответ не нужны:

    сервису важна только ветка `except TelegramAPIError`).
    """

    def __init__(self, message="fake telegram error"):
        Exception.__init__(self, message)


class FakeBot:
    def __init__(self) -> None:
        self.calls: list[tuple[str, dict]] = []
        self._next_message_id = 1000
        self.copy_message_error: Exception | None = None

    def _next_id(self) -> int:
        self._next_message_id += 1
        return self._next_message_id

    def _record(self, method: str, **kwargs) -> SimpleNamespace:
        self.calls.append((method, kwargs))
        return SimpleNamespace(message_id=self._next_id())

    def calls_of(self, method: str) -> list[dict]:
        return [kwargs for name, kwargs in self.calls if name == method]

    # --- методы, которые дёргает сервис ---
    async def send_message(self, **kwargs):
        return self._record("send_message", **kwargs)

    async def send_photo(self, **kwargs):
        return self._record("send_photo", **kwargs)

    async def send_video(self, **kwargs):
        return self._record("send_video", **kwargs)

    async def send_media_group(self, **kwargs):
        self.calls.append(("send_media_group", kwargs))
        return [SimpleNamespace(message_id=self._next_id()) for _ in kwargs["media"]]

    async def copy_message(self, **kwargs):
        self.calls.append(("copy_message", kwargs))
        if self.copy_message_error is not None:
            raise self.copy_message_error
        return SimpleNamespace(message_id=self._next_id())

    async def edit_message_reply_markup(self, **kwargs):
        return self._record("edit_message_reply_markup", **kwargs)

    async def edit_message_text(self, **kwargs):
        return self._record("edit_message_text", **kwargs)

    async def edit_message_caption(self, **kwargs):
        return self._record("edit_message_caption", **kwargs)


def _settings(tmp_path, **overrides) -> Settings:
    kwargs = {
        "bot_token": "123456:AAEtest",
        "admin_id": ADMIN_ID,
        "channel_id": CHANNEL_ID,
        "database_path": str(tmp_path / "bot.db"),
        "notify_on_approve": True,
        "notify_on_reject": True,
    }
    kwargs.update(overrides)
    return Settings(**kwargs)


def _text_message(text="Привет, канал!", message_id=10) -> Message:
    return Message(
        message_id=message_id,
        date=datetime.now(timezone.utc),
        chat=Chat(id=AUTHOR_ID, type="private"),
        from_user=User(
            id=AUTHOR_ID, is_bot=False, first_name="Alice", username="alice"
        ),
        text=text,
        entities=[MessageEntity(type="bold", offset=0, length=6)],
    )


def _photo_message(
    file_id: str, message_id: int, media_group_id=None, caption=None
) -> Message:
    return Message(
        message_id=message_id,
        date=datetime.now(timezone.utc),
        chat=Chat(id=AUTHOR_ID, type="private"),
        from_user=User(
            id=AUTHOR_ID, is_bot=False, first_name="Alice", username="alice"
        ),
        photo=[
            PhotoSize(file_id=file_id, file_unique_id=file_id, width=100, height=100)
        ],
        caption=caption,
        media_group_id=media_group_id,
    )


def _run(coro):
    return asyncio.run(coro)


async def _make(tmp_path, **overrides):
    settings = _settings(tmp_path, **overrides)
    storage = Storage(settings.database_path)
    await storage.init()
    bot = FakeBot()
    service = ModerationService(bot=bot, settings=settings, storage=storage)  # type: ignore[arg-type]
    return bot, storage, service


def test_submit_and_approve_publishes_and_notifies(tmp_path):
    async def scenario():
        bot, storage, service = await _make(tmp_path)

        suggestion = await service.submit_messages([_text_message()])
        assert suggestion.status == "pending"
        assert suggestion.admin_message_id is not None
        assert suggestion.admin_content_type == "text"

        # Админу ушло два сообщения: шапка (HTML, с упоминанием автора)
        # и само предложение с кнопками.
        sent = bot.calls_of("send_message")
        header = sent[0]
        assert header["chat_id"] == ADMIN_ID
        assert "alice" in header["text"]
        preview = sent[1]
        assert preview["chat_id"] == ADMIN_ID
        assert preview["reply_markup"] is not None
        # Форматирование автора передаётся сущностями, parse_mode отключён.
        assert preview["parse_mode"] is None
        assert preview["entities"]

        outcome = await service.approve(suggestion.id, ADMIN_ID)
        assert outcome == OUTCOME_APPROVED

        # Опубликовано в канал точной копией исходного сообщения.
        copies = bot.calls_of("copy_message")
        assert len(copies) == 1
        assert copies[0]["chat_id"] == CHANNEL_ID
        assert copies[0]["from_chat_id"] == AUTHOR_ID
        assert copies[0]["message_id"] == 10

        # У сообщения админа убраны кнопки.
        assert bot.calls_of("edit_message_reply_markup")

        # Автор уведомлён об одобрении.
        notifications = [
            c for c in bot.calls_of("send_message") if c["chat_id"] == AUTHOR_ID
        ]
        assert notifications and notifications[0]["text"] == USER_APPROVED_TEXT

        stored = await storage.get_suggestion(suggestion.id)
        assert stored is not None
        assert stored.status == "approved"
        assert len(stored.published_message_ids) == 1

        # Повторное одобрение НЕ публикует второй раз.
        outcome2 = await service.approve(suggestion.id, ADMIN_ID)
        assert outcome2 == OUTCOME_ALREADY_REVIEWED
        assert len(bot.calls_of("copy_message")) == 1

    _run(scenario())


def test_reject_does_not_publish(tmp_path):
    async def scenario():
        bot, storage, service = await _make(tmp_path)
        suggestion = await service.submit_messages([_text_message()])

        outcome = await service.reject(suggestion.id, ADMIN_ID)
        assert outcome == OUTCOME_REJECTED
        assert bot.calls_of("copy_message") == []

        stored = await storage.get_suggestion(suggestion.id)
        assert stored is not None and stored.status == "rejected"

        # Второе решение тем же предложением — уже обработано.
        assert (
            await service.approve(suggestion.id, ADMIN_ID) == OUTCOME_ALREADY_REVIEWED
        )

    _run(scenario())


def test_publish_failure_returns_to_queue(tmp_path):
    async def scenario():
        bot, storage, service = await _make(tmp_path)
        suggestion = await service.submit_messages([_photo_message("photo-file", 20)])

        # copy_message недоступен, а переотправка фото тоже падает:
        async def broken_send_photo(**kwargs):
            raise RuntimeError("no rights in channel")

        bot.send_photo = broken_send_photo  # type: ignore[method-assign]
        bot.copy_message_error = _FakeTelegramAPIError()

        outcome = await service.approve(suggestion.id, ADMIN_ID)
        assert outcome == OUTCOME_PUBLISH_FAILED

        stored = await storage.get_suggestion(suggestion.id)
        assert stored is not None and stored.status == "pending"

    _run(scenario())


def test_album_preview_and_publish_as_media_group(tmp_path):
    async def scenario():
        bot, _storage, service = await _make(tmp_path)
        messages = [
            _photo_message("p1", 30, media_group_id="grp-1", caption="Альбом!"),
            _photo_message("p2", 31, media_group_id="grp-1"),
        ]
        suggestion = await service.submit_messages(messages)
        assert suggestion.content_type == "media_group"
        assert suggestion.admin_content_type == "media_group_control"

        # Превью: альбом + отдельное сообщение с кнопками.
        assert len(bot.calls_of("send_media_group")) == 1
        control_messages = [
            c for c in bot.calls_of("send_message") if c.get("reply_markup") is not None
        ]
        assert len(control_messages) == 1

        outcome = await service.approve(suggestion.id, ADMIN_ID)
        assert outcome == OUTCOME_APPROVED

        # Публикация альбома — одним send_media_group в канал (не copy по частям).
        channel_groups = [
            c for c in bot.calls_of("send_media_group") if c["chat_id"] == CHANNEL_ID
        ]
        assert len(channel_groups) == 1
        media = channel_groups[0]["media"]
        assert len(media) == 2
        # Подпись с форматированием — только на первом элементе.
        assert media[0].caption == "Альбом!"
        assert media[1].caption is None

    _run(scenario())


def test_media_group_buffer_assembles_album(tmp_path):
    async def scenario():
        _bot, storage, service = await _make(tmp_path)
        buffer = MediaGroupBuffer(service, timeout=0.05)

        await buffer.add(_photo_message("p1", 40, media_group_id="grp-2"))
        await buffer.add(_photo_message("p2", 41, media_group_id="grp-2"))
        await asyncio.sleep(0.2)  # таймер буфера должен был сработать

        assert await storage.count_pending() == 1
        pending = await storage.list_pending()
        assert pending[0].content_type == "media_group"
        assert pending[0].message_ids == (40, 41)
        await buffer.close()

    _run(scenario())


def test_unknown_suggestion_outcome(tmp_path):
    async def scenario():
        _bot, _storage, service = await _make(tmp_path)
        assert await service.approve(987654, ADMIN_ID) == "not_found"
        assert await service.reject(987654, ADMIN_ID) == "not_found"

    _run(scenario())
