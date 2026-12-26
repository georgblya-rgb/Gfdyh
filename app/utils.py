"""Утилиты для работы с сообщениями Telegram.

Главная задача модуля — сериализовать входящее сообщение в словарь,
который можно положить в JSON-колонку SQLite и *потом* (возможно, через
часы после модерации) заново отправить это же содержимое — в личку
администратору или в канал — с сохранением форматирования.

Поэтому для каждого сообщения сохраняем:

* ``content_type`` (``text``, ``photo``, ``video``, ``sticker`` ...);
* ``file_id`` — «вечный» идентификатор файла у Telegram (по нему медиа
  можно переотправить в любой чат, не скачивая файл на сервер);
* текст и его ``entities`` / подпись и ``caption_entities`` — это списки
  MessageEntity (жирный, ссылки, спойлеры и т.д.); без них форматирование
  потерялось бы при переотправке;
* для отдельных типов — специфичные поля (координаты геолокации,
  телефон контакта и т.п.), нужные методам ``send_*``.
"""

from __future__ import annotations

import html
from typing import Any

from aiogram.types import Message, MessageEntity

# Человекочитаемые подписи типов контента — для шапки у администратора
# и для /pending.
CONTENT_TYPE_LABELS: dict[str, str] = {
    "text": "📝 Текст",
    "photo": "📷 Фото",
    "video": "🎬 Видео",
    "animation": "🎞 Анимация (GIF)",
    "document": "📎 Документ",
    "audio": "🎵 Аудио",
    "voice": "🎤 Голосовое сообщение",
    "video_note": "🎥 Видеосообщение",
    "sticker": "🏷 Стикер",
    "location": "📍 Геолокация",
    "venue": "📍 Место",
    "contact": "👤 Контакт",
    "poll": "📊 Опрос",
    "dice": "🎲 Игральная кость",
    "media_group": "🖼 Альбом (медиагруппа)",
}


def content_type_label(content_type: str) -> str:
    return CONTENT_TYPE_LABELS.get(content_type, f"Сообщение ({content_type})")


def extract_file_id(message: Message) -> str | None:
    """«Вечный» file_id медиа из сообщения, либо None для текста/гео/контакта.

    У фото Telegram присылает несколько размеров — берём самый большой
    (последний в списке), он же лучшего качества. У остальных типов
    имя поля совпадает с content_type: ``message.video.file_id``,
    ``message.sticker.file_id`` и т.д.
    """
    if message.content_type == "photo":
        if message.photo:
            return message.photo[-1].file_id
        return None
    media_obj: Any = getattr(message, message.content_type, None)
    return getattr(media_obj, "file_id", None)


def _entities_to_dicts(
    entities: list[MessageEntity] | None,
) -> list[dict[str, Any]]:
    if not entities:
        return []
    return [entity.model_dump() for entity in entities]


def dicts_to_entities(
    data: list[dict[str, Any]] | None,
) -> list[MessageEntity] | None:
    """Обратное преобразование: словари из БД → объекты MessageEntity.

    Возвращает None для пустого списка, чтобы в send_*-методы не уходил
    пустой аргумент (тогда сработает обычный parse_mode).
    """
    if not data:
        return None
    return [MessageEntity.model_validate(item) for item in data]


def serialize_message(message: Message) -> dict[str, Any]:
    """Превратить сообщение Telegram в JSON-совместимый словарь."""
    item: dict[str, Any] = {
        "message_id": message.message_id,
        "content_type": message.content_type,
        "file_id": extract_file_id(message),
        "text": message.text,
        "entities": _entities_to_dicts(message.entities),
        "caption": message.caption,
        "caption_entities": _entities_to_dicts(message.caption_entities),
    }

    # Поля, нужные send_location / send_venue / send_contact при
    # переотправке по сохранённым данным (публикация — запасной путь,
    # основной путь copy_message эти поля не использует).
    if message.location is not None:
        item["latitude"] = message.location.latitude
        item["longitude"] = message.location.longitude
    if message.venue is not None:
        item["latitude"] = message.venue.latitude
        item["longitude"] = message.venue.longitude
        item["title"] = message.venue.title
        item["address"] = message.venue.address
    if message.contact is not None:
        item["phone_number"] = message.contact.phone_number
        item["first_name"] = message.contact.first_name
        item["last_name"] = message.contact.last_name
        item["vcard"] = message.contact.vcard

    return item


def text_preview(message: Message, limit: int = 200) -> str:
    """Короткое текстовое представление сообщения для логов и списков."""
    text = message.text or message.caption or content_type_label(message.content_type)
    text = " ".join(text.split())  # схлопнуть переносы в одну строку
    if len(text) > limit:
        text = text[: limit - 1].rstrip() + "…"
    return text


def format_sender(user_id: int, username: str | None, full_name: str | None) -> str:
    """HTML-строка об отправителе для шапки сообщения администратору.

    Имя делаем кликабельной ссылкой ``tg://user?id=...`` — по ней
    администратор может открыть профиль автора прямо из Telegram.
    Всё пользовательское экранируем через html.escape: имя юзера
    может содержать ``<``, ``>`` и т.п., и бот работает в HTML-режиме.
    """
    display_name = html.escape(full_name) if full_name else "Без имени"
    linked_name = f'<a href="tg://user?id={user_id}">{display_name}</a>'
    username_part = f" (@{html.escape(username)})" if username else ""
    return f"{linked_name}{username_part} · ID: <code>{user_id}</code>"
