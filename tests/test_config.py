"""Тесты разбора конфигурации из окружения."""

from __future__ import annotations

import pytest

from app.config import Settings


@pytest.fixture(autouse=True)
def _base_env(monkeypatch):
    monkeypatch.setenv("BOT_TOKEN", "123456:AAEtest-token")
    monkeypatch.setenv("ADMIN_ID", "424242")
    monkeypatch.setenv("CHANNEL_ID", "-1001234567890")


def test_valid_config_defaults():
    settings = Settings.from_env(env_file=None)
    assert settings.admin_id == 424242
    assert settings.channel_id == -1001234567890
    # Значения по умолчанию из спеки.
    assert settings.rate_limit_count == 3
    assert settings.rate_limit_window == 3600
    assert settings.notify_on_approve is True
    assert settings.notify_on_reject is False


def test_bool_parsing_variants(monkeypatch):
    monkeypatch.setenv("NOTIFY_USER_ON_REJECT", "yes")
    monkeypatch.setenv("NOTIFY_USER_ON_APPROVE", "0")
    settings = Settings.from_env(env_file=None)
    assert settings.notify_on_reject is True
    assert settings.notify_on_approve is False


def test_missing_token_raises(monkeypatch):
    monkeypatch.delenv("BOT_TOKEN")
    with pytest.raises(ValueError, match="BOT_TOKEN"):
        Settings.from_env(env_file=None)


def test_bad_token_format_raises(monkeypatch):
    monkeypatch.setenv("BOT_TOKEN", "withoutcolon")
    with pytest.raises(ValueError, match="BOT_TOKEN"):
        Settings.from_env(env_file=None)


def test_missing_admin_raises(monkeypatch):
    monkeypatch.delenv("ADMIN_ID")
    with pytest.raises(ValueError, match="ADMIN_ID"):
        Settings.from_env(env_file=None)


def test_positive_channel_id_raises(monkeypatch):
    # ID канала всегда отрицательный (-100...); положительный — почти
    # наверняка ошибка конфигурации, падаем сразу при старте.
    monkeypatch.setenv("CHANNEL_ID", "1234567890")
    with pytest.raises(ValueError, match="CHANNEL_ID"):
        Settings.from_env(env_file=None)


def test_non_numeric_raises(monkeypatch):
    monkeypatch.setenv("ADMIN_ID", "@someusername")
    with pytest.raises(ValueError, match="ADMIN_ID"):
        Settings.from_env(env_file=None)
