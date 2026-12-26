"""Сервис модерации: приём предложений, превью админу, публикация, уведомления.

Логика намеренно вынесена из хэндлеров в отдельный сервис: хэндлеры только
разбирают update'ы Telegram, а вся «бизнес-логика» (очередь в БД, отправка
админу, публикация в канал) живёт здесь и тестируется без сети
(см. ``tests/test_services.py`` — там вместо настоящего Bot фейковый объект).

Ключевые моменты реализации:

* Публикация одиночного сообщения — ``copy_message``: Telegram копирует
  сообщение как есть, с форматированием и всеми вложениями.
  Если копирование по какой-то причине недоступно (например, защищённый
  контент), есть запасной путь — переотправка по сохранённому ``file_id``
  и сущностям (``_send_item``).
* Альбом нельзя опубликовать одним ``copy_message`` на элемент — альбом
  развалился бы на отдельные посты. Поэтому альбомы публикуются
  ``send_media_group`` с ``InputMediaPhoto/Video``, а подпись
  (с форматированием) ставится на первый элемент.
* Превью у администратора: одиночное сообщение переотправляется ему
  методом ``send_*`` по типу, чтобы к нему можно было прикрепить кнопки
  (у ``copy_message``/форварда кнопок быть не может). Для типов, которые
  так не переотправить (опросы и т.п.), используется запасной путь:
  ``copy_message`` + отдельное служебное сообщение с кнопками.
  У альбомов кнопки всегда в отдельном служебном сообщении после альбома:
  к сообщениям внутри альбома reply_markup не прикрепляется.
* Решение админа фиксируется в БД до публикации (``claim_for_review``):
  повторное нажатие кнопки не опубликует пост второй раз. Если публикация
  упала, предложение возвращается обратно в очередь (``reset_to_pending``).
"""

from __future__ import annotations

import asyncio
import logging
from datetime import datetime, timezone
from typing import Any

from aiogram import Bot
from aiogram.enums import ParseMode
from aiogram.exceptions import TelegramAPIError
from aiogram.types import (
    InlineKeyboardMarkup,
    InputMediaPhoto,
    InputMediaVideo,
    Message,
)

from .config import Settings
from .keyboards import moderation_keyboard
from .storage import STATUS_APPROVED, STATUS_REJECTED, Storage, Suggestion
from .utils import (
    content_type_label,
    dicts_to_entities,
    format_sender,
    serialize_message,
)

logger = logging.getLogger(__name__)

# Тексты пользователю. Вынесены константами, чтобы хэндлеры и буфер
# медиагрупп отправляли одно и то же.
USER_SUBMITTED_TEXT = (
    "✅ Спасибо! Ваше предложение отправлено на модерацию "
    "и будет опубликовано, если его одобрит администратор."
)
USER_APPROVED_TEXT = "🎉 Ваше предложение опубликовано в канале!"
USER_REJECTED_TEXT = "😔 Ваше предложение не прошло модерацию и не будет опубликовано."

# Исходы рассмотрения, возвращаемые approve()/reject() хэндлеру,
# который превращает их в текст всплывающего уведомления (toast).
OUTCOME_APPROVED = "approved"
OUTCOME_REJECTED = "rejected"
OUTCOME_ALREADY_REVIEWED = "already_reviewed"
OUTCOME_NOT_FOUND = "not_found"
OUTCOME_PUBLISH_FAILED = "publish_failed"

# Типы, у которых подпись правится через edit_message_caption.
_CAPTION_CONTENT_TYPES = {
    "photo",
    "video",
    "animation",
    "document",
    "audio",
    "voice",
    "video_note",
}

# Лимит длины подписи/текста у Telegram. Если дописать статус не влезает,
# мы просто не дописываем (кнопки при этом всё равно убираем).
_MAX_CAPTION_LENGTH = 1024
_MAX_TEXT_LENGTH = 4096


class UnsupportedContentError(ValueError):
    """Тип сообщения нельзя переотправить через send_* (опрос, кость и т.п.)."""


def _control_text(suggestion_id: int) -> str:
    """Текст служебного сообщения с кнопками (для альбомов и запасного пути)."""
    return (
        f"⬆️ Предложение <b>#{suggestion_id}</b> — нажмите «Одобрить» или «Отклонить»."
    )


class ModerationService:
    """Приём, модерация и публикация предложений."""

    def __init__(self, bot: Bot, settings: Settings, storage: Storage) -> None:
        self._bot = bot
        self._settings = settings
        self._storage = storage

    # ------------------------------------------------------------------
    # Приём предложения
    # ------------------------------------------------------------------

    async def submit_messages(self, messages: list[Message]) -> Suggestion:
        """Принять одно предложение (1 сообщение или собранный альбом).

        Сохраняет его в очередь, отправляет превью администратору
        (с кнопками) и возвращает сохранённую запись.
        """
        if not messages:
            raise ValueError("submit_messages вызван без сообщений")

        messages = sorted(messages, key=lambda m: m.message_id)
        first = messages[0]
        user = first.from_user
        if user is None:
            raise ValueError("У сообщения нет отправителя (from_user)")

        chat = first.chat
        is_album = len(messages) > 1 or first.media_group_id is not None
        content_type = "media_group" if is_album else first.content_type
        items = [serialize_message(message) for message in messages]

        suggestion_id = await self._storage.add_suggestion(
            user_id=user.id,
            username=user.username,
            full_name=user.full_name,
            chat_id=chat.id,
            content_type=content_type,
            message_ids=[m.message_id for m in messages],
            media_group_id=first.media_group_id,
            items=items,
        )

        # Запись нужна целиком (с id), чтобы собрать шапку для админа.
        suggestion = await self._storage.get_suggestion(suggestion_id)
        if suggestion is None:  # pragma: no cover - только что вставили
            raise RuntimeError(f"Предложение #{suggestion_id} не нашлось после вставки")

        admin_message_id, admin_content_type = await self._send_admin_preview(
            suggestion, messages
        )
        await self._storage.set_admin_message(
            suggestion_id, admin_message_id, admin_content_type
        )

        logger.info(
            "Новое предложение #%s: тип=%s, отправитель=%s (@%s), элементов=%s",
            suggestion_id,
            content_type,
            user.id,
            user.username,
            len(messages),
        )
        refreshed = await self._storage.get_suggestion(suggestion_id)
        return refreshed or suggestion

    async def _send_admin_preview(
        self, suggestion: Suggestion, messages: list[Message]
    ) -> tuple[int, str]:
        """Отправить админу шапку + содержимое + кнопки.

        Возвращает (id сообщения с кнопками, его тип) — эти данные
        сохраняются в БД, чтобы потом аккуратно завершить то сообщение.
        """
        admin_id = self._settings.admin_id

        # 1) Шапка: кто прислал, когда, что за тип. Отдельным сообщением,
        #    чтобы не портить форматирование/подпись самого предложения.
        await self._bot.send_message(
            chat_id=admin_id,
            text=self._admin_header(suggestion, messages_count=len(messages)),
            parse_mode=ParseMode.HTML,
        )

        keyboard = moderation_keyboard(suggestion.id)

        # 2) Альбом: отправляем альбом, а кнопки — следующим сообщением
        #    (к элементам альбома reply_markup не прикрепляется).
        if suggestion.content_type == "media_group":
            await self._bot.send_media_group(
                chat_id=admin_id,
                media=[
                    self._build_input_media(item, index == 0)
                    for index, item in enumerate(suggestion.items)
                ],
            )
            control = await self._bot.send_message(
                chat_id=admin_id,
                text=_control_text(suggestion.id),
                parse_mode=ParseMode.HTML,
                reply_markup=keyboard,
            )
            return control.message_id, "media_group_control"

        # 3) Одиночное сообщение: переотправляем по типу с кнопками.
        #    Если тип так не отправляется — запасной путь copy_message.
        first = messages[0]
        item = suggestion.items[0]
        try:
            sent = await self._send_item(item, admin_id, reply_markup=keyboard)
            return sent.message_id, first.content_type
        except Exception:
            logger.exception(
                "Не удалось переотправить предложение #%s методом send_*; "
                "используем copy_message + отдельное сообщение с кнопками",
                suggestion.id,
            )
            await self._bot.copy_message(
                chat_id=admin_id,
                from_chat_id=suggestion.chat_id,
                message_id=first.message_id,
            )
            control = await self._bot.send_message(
                chat_id=admin_id,
                text=_control_text(suggestion.id),
                parse_mode=ParseMode.HTML,
                reply_markup=keyboard,
            )
            return control.message_id, "control_message"

    def _admin_header(self, suggestion: Suggestion, messages_count: int) -> str:
        now = datetime.now(timezone.utc).strftime("%d.%m.%Y %H:%M UTC")
        header = (
            f"🆕 <b>Новое предложение #{suggestion.id}</b>\n"
            f"👤 Отправитель: {format_sender(suggestion.user_id, suggestion.username, suggestion.full_name)}\n"
            f"📎 Тип: {content_type_label(suggestion.content_type)}"
        )
        if suggestion.content_type == "media_group":
            header += f" ({messages_count} элементов)"
        header += f"\n🕐 Время: {now}"
        return header

    # ------------------------------------------------------------------
    # Публикация в канал
    # ------------------------------------------------------------------

    async def publish(self, suggestion: Suggestion) -> list[int]:
        """Опубликовать предложение в канал, вернуть ID сообщений в канале."""
        channel_id = self._settings.channel_id

        # Альбом — одним send_media_group, иначе он развалится на посты.
        if suggestion.content_type == "media_group":
            media = [
                self._build_input_media(item, index == 0)
                for index, item in enumerate(suggestion.items)
            ]
            sent_messages = await self._bot.send_media_group(
                chat_id=channel_id, media=media
            )
            return [message.message_id for message in sent_messages]

        item = suggestion.items[0]

        # Основной путь: точная копия исходного сообщения.
        try:
            sent = await self._bot.copy_message(
                chat_id=channel_id,
                from_chat_id=suggestion.chat_id,
                message_id=item["message_id"],
            )
            return [sent.message_id]
        except TelegramAPIError:
            logger.exception(
                "copy_message для предложения #%s не удался, пробуем переотправку",
                suggestion.id,
            )

        # Запасной путь: переотправка по file_id (например, если
        # исходное сообщение защищено от копирования).
        sent = await self._send_item(item, channel_id)
        return [sent.message_id]

    # ------------------------------------------------------------------
    # Рассмотрение (вызывается из callback_query админа)
    # ------------------------------------------------------------------

    async def approve(self, suggestion_id: int, admin_id: int) -> str:
        """Одобрить предложение: опубликовать в канал и уведомить автора."""
        suggestion = await self._storage.get_suggestion(suggestion_id)
        if suggestion is None:
            return OUTCOME_NOT_FOUND

        # Атомарно «забираем» предложение из очереди. Если админ нажмёт
        # кнопку ещё раз, здесь вернётся False — и второго поста не будет.
        if not await self._storage.claim_for_review(
            suggestion_id, STATUS_APPROVED, admin_id
        ):
            return OUTCOME_ALREADY_REVIEWED

        try:
            published_ids = await self.publish(suggestion)
        except Exception:
            # Публикация не удалась (нет прав у бота в канале и т.п.) —
            # возвращаем предложение в очередь, чтобы админ мог попробовать
            # ещё раз после исправления настроек, а не терял его.
            logger.exception(
                "Не удалось опубликовать предложение #%s, возвращаю в очередь",
                suggestion_id,
            )
            await self._storage.reset_to_pending(suggestion_id)
            return OUTCOME_PUBLISH_FAILED

        await self._storage.set_published_message_ids(suggestion_id, published_ids)
        await self._finish_admin_message(suggestion, approved=True)

        if self._settings.notify_on_approve:
            await self.notify_user(suggestion.user_id, USER_APPROVED_TEXT)

        logger.info(
            "Предложение #%s одобрено админом %s, опубликовано: %s",
            suggestion_id,
            admin_id,
            published_ids,
        )
        return OUTCOME_APPROVED

    async def reject(self, suggestion_id: int, admin_id: int) -> str:
        """Отклонить предложение: убрать из очереди и уведомить автора."""
        suggestion = await self._storage.get_suggestion(suggestion_id)
        if suggestion is None:
            return OUTCOME_NOT_FOUND

        if not await self._storage.claim_for_review(
            suggestion_id, STATUS_REJECTED, admin_id
        ):
            return OUTCOME_ALREADY_REVIEWED

        await self._finish_admin_message(suggestion, approved=False)

        if self._settings.notify_on_reject:
            await self.notify_user(suggestion.user_id, USER_REJECTED_TEXT)

        logger.info("Предложение #%s отклонено админом %s", suggestion_id, admin_id)
        return OUTCOME_REJECTED

    # ------------------------------------------------------------------
    # Внутренние помощники
    # ------------------------------------------------------------------

    def _build_input_media(self, item: dict[str, Any], is_first: bool):
        """Собрать InputMediaPhoto/Video из сериализованного элемента альбома.

        Подпись (и её сущности) имеет смысл только у первого элемента:
        Telegram показывает подпись всего альбома из caption первого фото/видео.
        """
        file_id = item.get("file_id")
        if not file_id:
            raise UnsupportedContentError(
                f"Элемент альбома типа {item.get('content_type')!r} без file_id"
            )
        caption = item.get("caption") if is_first else None
        caption_entities = (
            dicts_to_entities(item.get("caption_entities")) if is_first else None
        )
        common: dict[str, Any] = {
            "media": file_id,
            "caption": caption,
            "caption_entities": caption_entities,
            # parse_mode=None + сущности = форматирование точно как у автора;
            # без сущностей parse_mode тоже None, чтобы текст не парсился
            # дефолтным HTML бота (например, буквальные "<b>" в подписи).
            "parse_mode": None,
        }
        if item["content_type"] == "photo":
            return InputMediaPhoto(**common)
        if item["content_type"] == "video":
            return InputMediaVideo(**common)
        raise UnsupportedContentError(
            f"Тип {item['content_type']!r} не может быть элементом альбома"
        )

    async def _send_item(
        self,
        item: dict[str, Any],
        chat_id: int,
        reply_markup: InlineKeyboardMarkup | None = None,
    ) -> Message:
        """Переотправить одно сохранённое сообщение в чат по его типу.

        Используется для превью администратору (с кнопками) и как запасной
        путь публикации. Форматирование передаём сущностями и отключаем
        parse_mode (parse_mode=None), чтобы текст автора не перепарсился
        HTML-режимом бота.
        """
        content_type = item["content_type"]
        file_id = item.get("file_id")
        caption: str | None = item.get("caption") or None
        caption_entities = dicts_to_entities(item.get("caption_entities"))
        entities = dicts_to_entities(item.get("entities"))
        markup: dict[str, Any] = {"reply_markup": reply_markup}

        if content_type == "text":
            return await self._bot.send_message(
                chat_id=chat_id,
                text=item.get("text") or "",
                parse_mode=None,
                entities=entities,
                **markup,
            )
        if content_type == "photo":
            return await self._bot.send_photo(
                chat_id=chat_id,
                photo=file_id,
                caption=caption,
                parse_mode=None,
                caption_entities=caption_entities,
                **markup,
            )
        if content_type == "video":
            return await self._bot.send_video(
                chat_id=chat_id,
                video=file_id,
                caption=caption,
                parse_mode=None,
                caption_entities=caption_entities,
                **markup,
            )
        if content_type == "animation":
            return await self._bot.send_animation(
                chat_id=chat_id,
                animation=file_id,
                caption=caption,
                parse_mode=None,
                caption_entities=caption_entities,
                **markup,
            )
        if content_type == "document":
            return await self._bot.send_document(
                chat_id=chat_id,
                document=file_id,
                caption=caption,
                parse_mode=None,
                caption_entities=caption_entities,
                **markup,
            )
        if content_type == "audio":
            return await self._bot.send_audio(
                chat_id=chat_id,
                audio=file_id,
                caption=caption,
                parse_mode=None,
                caption_entities=caption_entities,
                **markup,
            )
        if content_type == "voice":
            return await self._bot.send_voice(
                chat_id=chat_id,
                voice=file_id,
                caption=caption,
                parse_mode=None,
                caption_entities=caption_entities,
                **markup,
            )
        if content_type == "video_note":
            # В новых версиях Bot API у video_note есть caption; если версия
            # библиотеки старее, вызов упадёт — для превью это поймает
            # запасной путь с copy_message, для публикации основного пути хватит.
            return await self._bot.send_video_note(
                chat_id=chat_id,
                video_note=file_id,
                caption=caption,
                parse_mode=None,
                caption_entities=caption_entities,
                **markup,
            )
        if content_type == "sticker":
            return await self._bot.send_sticker(
                chat_id=chat_id, sticker=file_id, **markup
            )
        if content_type == "location":
            return await self._bot.send_location(
                chat_id=chat_id,
                latitude=item["latitude"],
                longitude=item["longitude"],
                **markup,
            )
        if content_type == "venue":
            return await self._bot.send_venue(
                chat_id=chat_id,
                latitude=item["latitude"],
                longitude=item["longitude"],
                title=item.get("title") or "Место",
                address=item.get("address"),
                **markup,
            )
        if content_type == "contact":
            return await self._bot.send_contact(
                chat_id=chat_id,
                phone_number=item["phone_number"],
                first_name=item.get("first_name") or "",
                last_name=item.get("last_name"),
                vcard=item.get("vcard"),
                **markup,
            )

        raise UnsupportedContentError(
            f"Тип {content_type!r} нельзя переотправить через send_*"
        )

    async def _finish_admin_message(
        self, suggestion: Suggestion, *, approved: bool
    ) -> None:
        """Завершить сообщение с кнопками у админа после решения.

        Убираем клавиатуру и — где это возможно по типу сообщения —
        дописываем в текст/подпись «✅ Опубликовано» / «❌ Отклонено».
        Все ошибки здесь некритичны: публикация уже состоялась,
        потерю косметического редактирования только логируем.
        """
        if suggestion.admin_message_id is None:
            return

        admin_id = self._settings.admin_id
        message_id = suggestion.admin_message_id
        status_line = "\n\n✅ Опубликовано" if approved else "\n\n❌ Отклонено"

        try:
            await self._bot.edit_message_reply_markup(
                chat_id=admin_id,
                message_id=message_id,
                reply_markup=None,
            )
        except Exception:
            logger.debug(
                "Не удалось убрать кнопки у предложения #%s (сообщение могло устареть)",
                suggestion.id,
                exc_info=True,
            )

        admin_content_type = suggestion.admin_content_type
        item = suggestion.items[0] if suggestion.items else {}

        try:
            if admin_content_type in {"media_group_control", "control_message"}:
                await self._bot.edit_message_text(
                    chat_id=admin_id,
                    message_id=message_id,
                    text=_control_text(suggestion.id) + status_line,
                    parse_mode=ParseMode.HTML,
                )
            elif admin_content_type == "text":
                original_text = item.get("text") or ""
                if len(original_text) + len(status_line) <= _MAX_TEXT_LENGTH:
                    await self._bot.edit_message_text(
                        chat_id=admin_id,
                        message_id=message_id,
                        text=original_text + status_line,
                        parse_mode=None,
                        entities=dicts_to_entities(item.get("entities")),
                    )
            elif admin_content_type in _CAPTION_CONTENT_TYPES:
                original_caption = item.get("caption") or ""
                if len(original_caption) + len(status_line) <= _MAX_CAPTION_LENGTH:
                    await self._bot.edit_message_caption(
                        chat_id=admin_id,
                        message_id=message_id,
                        caption=original_caption + status_line,
                        parse_mode=None,
                        caption_entities=dicts_to_entities(
                            item.get("caption_entities")
                        ),
                    )
            # Для остальных типов (стикер, геолокация...) текст не правится —
            # достаточно убранных кнопок и toast-уведомления «Опубликовано».
        except Exception:
            logger.debug(
                "Не удалось дописать статус решения к предложению #%s",
                suggestion.id,
                exc_info=True,
            )

    async def notify_user(self, user_id: int, text: str) -> None:
        """Отправить автору результат модерации (ошибки глотаем с логом).

        Пользователь мог заблокировать бота после отправки — это не должно
        ронять обработку решения администратором.
        """
        try:
            await self._bot.send_message(chat_id=user_id, text=text)
        except Exception:
            logger.warning(
                "Не удалось уведомить пользователя %s (возможно, он заблокировал бота)",
                user_id,
                exc_info=True,
            )


class MediaGroupBuffer:
    """Сборка медиагрупп (альбомов) в одно предложение.

    Telegram присылает альбом отдельными update'ами с одинаковым
    ``media_group_id``. Нам нужно дождаться конца альбома и отправить
    его одним предложением. Стратегия «debounce»: каждое новое сообщение
    альбома отменяет таймер и ставит новый на ``timeout`` секунд —
    альбом считается собранным, когда пауза между сообщениями превысила
    timeout (обычно хватает 1.5 сек с большим запасом).
    """

    def __init__(self, service: ModerationService, timeout: float = 1.5) -> None:
        self._service = service
        self._timeout = timeout
        self._buffers: dict[tuple[int, str], list[Message]] = {}
        self._tasks: dict[tuple[int, str], asyncio.Task[None]] = {}

    async def add(self, message: Message) -> bool:
        """Добавить сообщение альбома в буфер. True — если это первое в альбоме."""
        if not message.media_group_id:
            raise ValueError("MediaGroupBuffer.add вызван для одиночного сообщения")

        key = (message.chat.id, message.media_group_id)
        is_first = key not in self._buffers
        self._buffers.setdefault(key, []).append(message)

        # Сбрасываем таймер: альбом ещё может дополняться.
        task = self._tasks.get(key)
        if task is not None:
            task.cancel()
        self._tasks[key] = asyncio.create_task(self._flush_later(key))
        return is_first

    async def _flush_later(self, key: tuple[int, str]) -> None:
        try:
            await asyncio.sleep(self._timeout)
        except asyncio.CancelledError:
            return  # Таймер сбросили новым сообщением альбома — это нормально.
        await self.flush(key)

    async def flush(self, key: tuple[int, str]) -> None:
        """Отправить собранный альбом одним предложением."""
        messages = self._buffers.pop(key, [])
        self._tasks.pop(key, None)
        if not messages:
            return

        messages.sort(key=lambda m: m.message_id)
        try:
            await self._service.submit_messages(messages)
        except Exception:
            logger.exception(
                "Не удалось отправить альбом (%s сообщ.) на модерацию", len(messages)
            )
            # Попробуем честно сказать об этом автору.
            await self._notify_submit_failed(messages[0].chat.id)
            return

        # Подтверждение автору — один раз на весь альбом, после успешной сборки.
        try:
            await self._service.notify_user(messages[0].chat.id, USER_SUBMITTED_TEXT)
        except Exception:  # notify_user сам глотает ошибки; страховка
            logger.debug("Не удалось подтвердить приём альбома", exc_info=True)

    async def _notify_submit_failed(self, chat_id: int) -> None:
        try:
            await self._service.notify_user(
                chat_id,
                "⚠️ Не удалось отправить ваш альбом на модерацию. "
                "Попробуйте отправить ещё раз.",
            )
        except Exception:
            logger.debug("Не удалось сообщить автору об ошибке альбома", exc_info=True)

    async def close(self) -> None:
        """Отменить висящие таймеры (вызывается при остановке бота)."""
        for task in self._tasks.values():
            task.cancel()
        self._tasks.clear()
