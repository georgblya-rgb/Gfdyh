"""Обработчики для администратора: /status, /pending и кнопки модерации.

Доступ сюда — только по числовому ``ADMIN_ID`` из конфигурации:
проверка делается вручную в каждом хэндлере (несколько строк, зато
явно видно, что чужим сюда нельзя). ID администратора берётся из
workflow-data диспетчера (``dp["settings"]`` в bot.py).

Callback-данные кнопок: ``mod:approve:<id>`` / ``mod:reject:<id>`` —
разбираются ``keyboards.parse_moderation_callback``.
"""

from __future__ import annotations

import logging

from aiogram import F, Router
from aiogram.filters import Command
from aiogram.types import CallbackQuery, Message

from ..config import Settings
from ..keyboards import (
    ACTION_APPROVE,
    parse_moderation_callback,
)
from ..services import (
    OUTCOME_ALREADY_REVIEWED,
    OUTCOME_APPROVED,
    OUTCOME_NOT_FOUND,
    OUTCOME_PUBLISH_FAILED,
    OUTCOME_REJECTED,
    ModerationService,
)
from ..storage import STATUS_APPROVED, STATUS_REJECTED, Storage
from ..utils import content_type_label

logger = logging.getLogger(__name__)

router = Router(name="admin")


def _is_admin(user_id: int | None, settings: Settings) -> bool:
    return user_id is not None and user_id == settings.admin_id


@router.message(Command("status"), F.chat.type == "private")
async def cmd_status(message: Message, settings: Settings, storage: Storage) -> None:
    """/status — только для администратора: сколько предложений в очереди."""
    if not _is_admin(message.from_user.id if message.from_user else None, settings):
        await message.answer("⛔ Эта команда только для администратора.")
        return

    pending = await storage.count_pending()
    approved = await storage.count_by_status(STATUS_APPROVED)
    rejected = await storage.count_by_status(STATUS_REJECTED)
    await message.answer(
        "📊 <b>Статус бота</b>\n\n"
        f"⏳ Предложений в очереди: <b>{pending}</b>\n"
        f"✅ Одобрено всего: <b>{approved}</b>\n"
        f"❌ Отклонено всего: <b>{rejected}</b>"
    )


@router.message(Command("pending"), F.chat.type == "private")
async def cmd_pending(message: Message, settings: Settings, storage: Storage) -> None:
    """/pending — список самых старых предложений, ожидающих решения."""
    if not _is_admin(message.from_user.id if message.from_user else None, settings):
        await message.answer("⛔ Эта команда только для администратора.")
        return

    pending = await storage.list_pending(limit=20)
    if not pending:
        await message.answer("🎉 Очередь пуста — предложений на модерации нет.")
        return

    lines = [f"⏳ <b>В очереди: {len(pending)}</b> (старые сверху)\n"]
    for suggestion in pending:
        author = f"@{suggestion.username}" if suggestion.username else "без username"
        lines.append(
            f"• <b>#{suggestion.id}</b> — {content_type_label(suggestion.content_type)}, "
            f"{author}, {suggestion.created_at} UTC\n"
            "  Кнопки — в сообщении выше с самим предложением."
        )
    await message.answer("\n".join(lines))


@router.callback_query(F.data.startswith("mod:"))
async def handle_moderation_callback(
    callback: CallbackQuery,
    settings: Settings,
    service: ModerationService,
) -> None:
    """Нажатие «✅ Одобрить» / «❌ Отклонить» под предложением."""
    parsed = parse_moderation_callback(callback.data)
    if parsed is None:
        await callback.answer("Непонятная кнопка.", show_alert=True)
        return
    action, suggestion_id = parsed

    # Кнопки мог нажать кто угодно, если переслать сообщение, — требуем админа.
    if not _is_admin(callback.from_user.id, settings):
        await callback.answer(
            "⛔ Решать могут только администраторы бота.", show_alert=True
        )
        return

    admin_id = settings.admin_id
    if action == ACTION_APPROVE:
        outcome = await service.approve(suggestion_id, admin_id)
    else:
        outcome = await service.reject(suggestion_id, admin_id)

    # Тост (всплывающее подтверждение) под кнопкой + критичные случаи alert'ом.
    toast_by_outcome: dict[str, tuple[str, bool]] = {
        OUTCOME_APPROVED: (f"✅ Предложение #{suggestion_id} опубликовано", False),
        OUTCOME_REJECTED: (f"❌ Предложение #{suggestion_id} отклонено", False),
        OUTCOME_ALREADY_REVIEWED: (
            f"Предложение #{suggestion_id} уже обработано ранее.",
            True,
        ),
        OUTCOME_NOT_FOUND: (f"Предложение #{suggestion_id} не найдено.", True),
        OUTCOME_PUBLISH_FAILED: (
            (
                "⚠️ Не удалось опубликовать в канал. "
                "Предложение возвращено в очередь — проверьте права бота "
                "в канале и нажмите «Одобрить» ещё раз."
            ),
            True,
        ),
    }
    text, show_alert = toast_by_outcome.get(outcome, ("Обработано.", False))
    await callback.answer(text, show_alert=show_alert)
