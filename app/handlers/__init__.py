"""Хэндлеры бота.

Порядок роутеров важен: сначала ``admin`` (команды /status, /pending
и callback'и кнопок), потом ``user`` с его catch-all «любое сообщение —
предложение». Иначе catch-all перехватил бы администраторские команды.
"""

from .admin import router as admin_router
from .user import router as user_router

__all__ = ["admin_router", "user_router"]
