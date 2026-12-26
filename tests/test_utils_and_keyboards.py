"""Тесты сериализации сообщений (сохранение форматирования) и клавиатур."""

from __future__ import annotations

from datetime import datetime, timezone

from aiogram.types import Chat, Message, MessageEntity, PhotoSize, User

from app.keyboards import moderation_keyboard, parse_moderation_callback
from app.utils import (
    dicts_to_entities,
    extract_file_id,
    format_sender,
    serialize_message,
    text_preview,
)


def _user() -> User:
    return User(id=111, is_bot=False, first_name="Alice", username="alice")


def _chat() -> Chat:
    return Chat(id=111, type="private")


def test_keyboard_callback_data():
    markup = moderation_keyboard(42)
    buttons = markup.inline_keyboard[0]
    assert buttons[0].text == "✅ Одобрить"
    assert buttons[0].callback_data == "mod:approve:42"
    assert buttons[1].text == "❌ Отклонить"
    assert buttons[1].callback_data == "mod:reject:42"
    # У callback_data лимит Telegram — 64 байта.
    assert len(buttons[0].callback_data.encode()) <= 64


def test_parse_moderation_callback():
    assert parse_moderation_callback("mod:approve:7") == ("approve", 7)
    assert parse_moderation_callback("mod:reject:7") == ("reject", 7)
    assert parse_moderation_callback("mod:approve:abc") is None
    assert parse_moderation_callback("something:else:1") is None
    assert parse_moderation_callback("mod:unknown:1") is None
    assert parse_moderation_callback(None) is None
    assert parse_moderation_callback("") is None


def test_extract_file_id_takes_largest_photo():
    message = Message(
        message_id=1,
        date=datetime.now(timezone.utc),
        chat=_chat(),
        from_user=_user(),
        photo=[
            PhotoSize(file_id="small", file_unique_id="s", width=90, height=90),
            PhotoSize(file_id="big", file_unique_id="b", width=1280, height=1280),
        ],
    )
    assert extract_file_id(message) == "big"


def test_serialize_roundtrips_entities():
    entities = [
        MessageEntity(type="bold", offset=0, length=6),
        MessageEntity(type="text_link", offset=7, length=4, url="https://example.com"),
    ]
    message = Message(
        message_id=5,
        date=datetime.now(timezone.utc),
        chat=_chat(),
        from_user=_user(),
        text="Жирный ссылка",
        entities=entities,
    )
    item = serialize_message(message)
    assert item["content_type"] == "text"
    assert item["text"] == "Жирный ссылка"
    assert item["file_id"] is None

    restored = dicts_to_entities(item["entities"])
    assert restored is not None and len(restored) == 2
    assert restored[0].type == "bold"
    assert restored[1].url == "https://example.com"
    # Пустой список превращается в None — чтобы не слать пустых сущностей.
    assert dicts_to_entities([]) is None


def test_format_sender_escapes_html():
    rendered = format_sender(111, "al<script>ice", "A&B <b>bold</b>")
    assert "&lt;script&gt;" in rendered
    assert "A&amp;B &lt;b&gt;bold&lt;/b&gt;" in rendered
    assert "tg://user?id=111" in rendered


def test_text_preview_truncates():
    message = Message(
        message_id=1,
        date=datetime.now(timezone.utc),
        chat=_chat(),
        from_user=_user(),
        text="слово " * 100,
    )
    preview = text_preview(message, limit=50)
    assert len(preview) <= 50
    assert preview.endswith("…")
