"""Обработчики для обычных пользователей: /start, /help и приём предложений.

Логика разделения обязанностей:

* этот модуль только разбирает update'ы и зовёт ``ModerationService``;
* одиночные сообщения отправляются в сервис сразу;
* альбомы (у всех сообщений один ``media_group_id``) складываются
  в ``MediaGroupBuffer``, который через timeout соберёт их в одно
  предложение (подтверждение автору придёт один раз на весь альбом).

FSM здесь не нужен: у пользователя нет многошагового диалога —
прислал что угодно → оно ушло на модерацию.
"""

from __future__ import annotations

import logging

from aiogram import F, Router
from aiogram.filters import Command, CommandStart
from aiogram.types import Message

from ..config import Settings
from ..services import (
    USER_SUBMITTED_TEXT,
    MediaGroupBuffer,
    ModerationService,
)

logger = logging.getLogger(__name__)

router = Router(name="user")

_START_TEXT = (
    "👋 Привет! Это бот предложений для нашего канала.\n\n"
    "Пришлите сюда текст, фото, видео, документ, голосовое или что-то ещё — "
    "и это попадёт на модерацию администратору. "
    "Если предложение одобрят, оно появится в канале.\n\n"
    "Несколько фото/видео одним альбомом тоже можно — бот соберёт их в один пост.\n"
    "Подробнее: /help"
)

_HELP_TEXT = (
    "ℹ️ <b>Как пользоваться</b>\n\n"
    "1. Пришлите боту любое сообщение: текст, фото, видео, документ, "
    "голосовое, стикер и т.д. — это и есть предложение для канала.\n"
    "2. Предложение НЕ публикуется сразу: оно уходит администратору на модерацию.\n"
    "3. Если администратор одобрит — пост появится в канале, а вам придёт уведомление.\n\n"
    "Медиагруппа: отправьте несколько фото/видео «альбомом» (в Telegram это "
    "несколько файлов одним сообщением) — они будут опубликованы одним постом.\n\n"
    "Антиспам: не более {rate_limit_count} предложений за {rate_window} "
    "от одного пользователя.\n\n"
    "Команды: /start — приветствие, /help — эта справка."
)


def _format_window(seconds: int) -> str:
    """Человекочитаемое окно антиспама: 3600 -> «1 ч.», 1800 -> «30 мин.»."""
    if seconds % 86400 == 0:
        return f"{seconds // 86400} дн."
    if seconds % 3600 == 0:
        return f"{seconds // 3600} ч."
    if seconds % 60 == 0:
        return f"{seconds // 60} мин."
    return f"{seconds} сек."


@router.message(CommandStart(), F.chat.type == "private")
async def cmd_start(message: Message, settings: Settings) -> None:
    text = _START_TEXT
    if message.from_user is not None and message.from_user.id == settings.admin_id:
        text += (
            "\n\n🔧 Вы администратор: доступны команды /status и /pending, "
            "а предложения приходят вам сюда кнопками «Одобрить / Отклонить»."
        )
    await message.answer(text)


@router.message(Command("help"), F.chat.type == "private")
async def cmd_help(message: Message, settings: Settings) -> None:
    await message.answer(
        _HELP_TEXT.format(
            rate_limit_count=settings.rate_limit_count,
            rate_window=_format_window(settings.rate_limit_window),
        )
    )


@router.message(F.chat.type == "private")
async def handle_suggestion(
    message: Message,
    service: ModerationService,
    settings: Settings,
    media_group_buffer: MediaGroupBuffer,
) -> None:
    """Catch-all: любое не-командное сообщение в личке — это предложение.

    Антиспам (лимит предложений) при этом уже отработал в middleware
    и сюда не пропускает превысивших лимит.
    """
    user = message.from_user
    if user is None:
        return

    # Администратор шлёт предложения не через очередь на самого себя:
    # иначе каждое его сообщение превращалось бы в самовысылку на модерацию.
    if user.id == settings.admin_id:
        await message.answer(
            "Вы администратор этого бота 🙂\n"
            "Предложения от пользователей будут приходить вам сюда "
            "с кнопками «Одобрить / Отклонить».\n"
            "Проверить очередь: /status, список ожидающих: /pending"
        )
        return

    # Неизвестные команды (/foobar) не считаем предложениями.
    if message.text and message.text.startswith("/"):
        await message.answer("Неизвестная команда. Нажмите /help — там всё описано.")
        return

    # Альбом: кладём в буфер, подтверждение придёт после сборки альбома
    # (один раз на весь альбом, см. MediaGroupBuffer.flush).
    if message.media_group_id:
        await media_group_buffer.add(message)
        return

    # Обычное одиночное сообщение: сразу в очередь модерации.
    try:
        await service.submit_messages([message])
    except Exception:
        logger.exception("Не удалось принять предложение от пользователя %s", user.id)
        await message.answer(
            "⚠️ Не удалось отправить предложение на модерацию. "
            "Попробуйте ещё раз чуть позже."
        )
        return

    await message.answer(USER_SUBMITTED_TEXT)
