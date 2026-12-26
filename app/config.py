"""Конфигурация бота.

Все секреты и идентификаторы берутся из переменных окружения
(обычно — из файла ``.env`` рядом с ``bot.py``). Никаких токенов
в коде быть не должно: ``.env`` добавлен в ``.gitignore``.

Пример заполнения см. в ``.env.example`` и в README.
"""

from __future__ import annotations

import os
from dataclasses import dataclass, field
from pathlib import Path

from dotenv import load_dotenv


def _parse_bool(name: str, value: str) -> bool:
    """Разобрать булеву переменную окружения.

    Понимает ``true/false``, ``1/0``, ``yes/no``, ``on/off``
    (в любом регистре), чтобы ``.env`` можно было писать как удобно.
    """
    normalized = value.strip().lower()
    if normalized in {"1", "true", "yes", "on"}:
        return True
    if normalized in {"0", "false", "no", "off"}:
        return False
    raise ValueError(f"Переменная {name} должна быть true/false (получено: {value!r})")


def _parse_int(name: str, value: str) -> int:
    try:
        return int(value.strip())
    except (TypeError, ValueError) as exc:
        raise ValueError(
            f"Переменная {name} должна быть целым числом (получено: {value!r})"
        ) from exc


@dataclass(frozen=True)
class Settings:
    """Настройки бота. Создаётся один раз при старте (``from_env``)."""

    # Токен бота от @BotFather, например "123456789:AAE...."
    # repr=False: токен не должен случайно попасть в логи через print(settings).
    bot_token: str = field(repr=False)
    # Числовой ID администратора (владельца бота) — куда слать предложения.
    admin_id: int
    # ID канала в формате Telegram: -100................ (отрицательный).
    channel_id: int

    # Путь к файлу SQLite. Папка создастся автоматически.
    database_path: str = "data/bot.db"

    # Уведомлять ли автора о результате модерации.
    notify_on_approve: bool = True
    notify_on_reject: bool = False

    # Антиспам: не более N предложений от одного пользователя за окно (сек.).
    rate_limit_count: int = 3
    rate_limit_window: int = 3600  # 1 час

    # Сколько секунд ждать следующую часть альбома (media group),
    # прежде чем считать альбом собранным.
    media_group_timeout: float = 1.5

    log_level: str = "INFO"

    @classmethod
    def from_env(cls, env_file: str | Path | None = ".env") -> Settings:
        """Считать настройки из окружения (и, при наличии, из ``.env``).

        ``env_file=None`` отключает чтение файла — удобно в тестах,
        где переменные выставляются напрямую через ``monkeypatch.setenv``.
        """
        if env_file is not None:
            # Если файла нет, load_dotenv просто ничего не сделает —
            # переменные могут быть заданы настоящим окружением (systemd, Docker...).
            load_dotenv(env_file)

        token = os.getenv("BOT_TOKEN", "").strip()
        if not token:
            raise ValueError(
                "Не задана переменная BOT_TOKEN. Создайте бота у @BotFather "
                "и укажите токен в .env (см. .env.example)."
            )
        if ":" not in token or " " in token:
            raise ValueError(
                "BOT_TOKEN выглядит некорректно: ожидается формат "
                "'123456789:AA...' из сообщения @BotFather."
            )

        raw_admin = os.getenv("ADMIN_ID", "").strip()
        if not raw_admin:
            raise ValueError(
                "Не задана переменная ADMIN_ID (ваш числовой Telegram ID). "
                "Как получить — см. README, шаг 3."
            )
        admin_id = _parse_int("ADMIN_ID", raw_admin)
        if admin_id <= 0:
            raise ValueError("ADMIN_ID должен быть положительным числом.")

        raw_channel = os.getenv("CHANNEL_ID", "").strip()
        if not raw_channel:
            raise ValueError(
                "Не задана переменная CHANNEL_ID (ID канала, например -1001234567890). "
                "Как получить — см. README, шаг 3."
            )
        channel_id = _parse_int("CHANNEL_ID", raw_channel)
        if channel_id >= 0:
            raise ValueError(
                "CHANNEL_ID должен быть отрицательным числом вида -100.... "
                "Это ID именно канала/супергруппы, а не @username и не ваш личный ID."
            )

        settings = cls(
            bot_token=token,
            admin_id=admin_id,
            channel_id=channel_id,
            database_path=os.getenv("DATABASE_PATH", "data/bot.db").strip()
            or "data/bot.db",
            notify_on_approve=_parse_bool(
                "NOTIFY_USER_ON_APPROVE",
                os.getenv("NOTIFY_USER_ON_APPROVE", "true"),
            ),
            notify_on_reject=_parse_bool(
                "NOTIFY_USER_ON_REJECT",
                os.getenv("NOTIFY_USER_ON_REJECT", "false"),
            ),
            rate_limit_count=_parse_int(
                "RATE_LIMIT_COUNT", os.getenv("RATE_LIMIT_COUNT", "3")
            ),
            rate_limit_window=_parse_int(
                "RATE_LIMIT_WINDOW", os.getenv("RATE_LIMIT_WINDOW", "3600")
            ),
            media_group_timeout=float(
                os.getenv("MEDIA_GROUP_TIMEOUT", "1.5").strip() or "1.5"
            ),
            log_level=os.getenv("LOG_LEVEL", "INFO").strip().upper() or "INFO",
        )

        # Дополнительные проверки, которые дешевле делать при старте,
        # чем ловить загадочные ошибки Telegram API потом.
        if settings.rate_limit_count < 1:
            raise ValueError("RATE_LIMIT_COUNT должен быть не меньше 1.")
        if settings.rate_limit_window < 1:
            raise ValueError("RATE_LIMIT_WINDOW должен быть не меньше 1 секунды.")
        if settings.media_group_timeout <= 0:
            raise ValueError("MEDIA_GROUP_TIMEOUT должен быть больше 0.")
        return settings
