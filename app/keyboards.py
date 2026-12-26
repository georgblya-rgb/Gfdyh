"""Inline-клавиатуры.

Единственная клавиатура бота — кнопки модерации под сообщением
администратора:

    [ ✅ Одобрить ] [ ❌ Отклонить ]

callback_data имеет вид ``mod:approve:<id>`` / ``mod:reject:<id>``,
где ``id`` — первичный ключ предложения в SQLite. Именно поэтому ID
блока ссылок короткий: лимит Telegram на callback_data — 64 байта.
"""

from __future__ import annotations

from aiogram.types import InlineKeyboardButton, InlineKeyboardMarkup

CALLBACK_PREFIX = "mod"
ACTION_APPROVE = "approve"
ACTION_REJECT = "reject"


def moderation_keyboard(suggestion_id: int) -> InlineKeyboardMarkup:
    """Кнопки «Одобрить / Отклонить» для предложения № suggestion_id."""
    return InlineKeyboardMarkup(
        inline_keyboard=[
            [
                InlineKeyboardButton(
                    text="✅ Одобрить",
                    callback_data=f"{CALLBACK_PREFIX}:{ACTION_APPROVE}:{suggestion_id}",
                ),
                InlineKeyboardButton(
                    text="❌ Отклонить",
                    callback_data=f"{CALLBACK_PREFIX}:{ACTION_REJECT}:{suggestion_id}",
                ),
            ]
        ]
    )


def parse_moderation_callback(data: str | None) -> tuple[str, int] | None:
    """Разобрать callback_data вида ``mod:approve:42``.

    Возвращает ``(action, suggestion_id)`` или ``None``, если формат не тот
    (например, это вообще не наша кнопка).
    """
    if not data:
        return None
    parts = data.split(":")
    if len(parts) != 3 or parts[0] != CALLBACK_PREFIX:
        return None
    action = parts[1]
    if action not in {ACTION_APPROVE, ACTION_REJECT}:
        return None
    try:
        suggestion_id = int(parts[2])
    except ValueError:
        return None
    return action, suggestion_id
