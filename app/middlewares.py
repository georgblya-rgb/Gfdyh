"""Middleware и фильтры.

Сейчас здесь один middleware — антиспам (``RateLimitMiddleware``)
и его чистая логика скользящего окна (``RateLimiter``), которую удобно
тестировать без Telegram.

Как это работает:

* каждое пользовательское сообщение (кроме команд ``/...`` и сообщений
  самого администратора) проходит через ``RateLimiter.allow(user_id)``;
* альбом считается одним предложением: если у сообщения есть
  ``media_group_id``, которое мы уже видели от этого пользователя
  в последние пару минут, оно пропускается без подсчёта —
  иначе фото из альбома «съедали» бы весь лимит;
* если лимит исчерпан, обработчик не вызывается, а пользователь
  получает одно вежливое сообщение «подождите».
"""

from __future__ import annotations

import time
from collections import defaultdict, deque
from collections.abc import Awaitable, Callable
from typing import Any

from aiogram import BaseMiddleware
from aiogram.types import TelegramObject

# Как долго помним media_group_id, чтобы не считать куски одного альбома
# за отдельные предложения. Альбом приходит практически мгновенно,
# поэтому минуты с запасом достаточно.
_MEDIA_GROUP_MEMORY_SECONDS = 120.0


class RateLimiter:
    """Скользящее окно: не более ``limit`` событий за ``window`` секунд.

    Например, ``RateLimiter(limit=3, window=3600)`` — 3 предложения в час.
    Хранилище — в памяти: после рестарта бота счётчики сбросятся,
    что для антиспама приемлемо (очередь модерации при этом не теряется,
    она в SQLite).
    """

    def __init__(self, limit: int, window: float) -> None:
        if limit < 1:
            raise ValueError("limit должен быть не меньше 1")
        if window <= 0:
            raise ValueError("window должен быть больше 0")
        self._limit = limit
        self._window = float(window)
        self._events: dict[int, deque[float]] = defaultdict(deque)

    def allow(self, user_id: int, *, now: float | None = None) -> bool:
        """Пропустить событие, если лимит ещё не исчерпан, иначе отклонить."""
        moment = time.time() if now is None else now
        bucket = self._events[user_id]
        # Убираем события, которые уже выехали за пределы окна.
        cutoff = moment - self._window
        while bucket and bucket[0] <= cutoff:
            bucket.popleft()
        if len(bucket) >= self._limit:
            return False
        bucket.append(moment)
        return True

    def remaining(self, user_id: int, *, now: float | None = None) -> int:
        """Сколько предложений пользователь ещё может прислать в этом окне."""
        moment = time.time() if now is None else now
        bucket = self._events[user_id]
        cutoff = moment - self._window
        while bucket and bucket[0] <= cutoff:
            bucket.popleft()
        return max(0, self._limit - len(bucket))


# Тип обработчика в цепочке middleware aiogram 3.x.
Handler = Callable[[TelegramObject, dict[str, Any]], Awaitable[Any]]


class RateLimitMiddleware(BaseMiddleware):
    """Пропускает сообщения дальше только в пределах лимита антиспама."""

    def __init__(self, limiter: RateLimiter, admin_id: int) -> None:
        super().__init__()
        self._limiter = limiter
        self._admin_id = admin_id
        # (user_id, media_group_id) -> (момент первого события альбома, пропущен ли он)
        # Флаг нужен, чтобы заблокированный из-за лимита альбом не «протекал»
        # в обработчик кусками начиная со второго сообщения.
        self._seen_groups: dict[tuple[int, str], tuple[float, bool]] = {}

    async def __call__(
        self, handler: Handler, event: TelegramObject, data: dict[str, Any]
    ) -> Any:
        # Middleware зарегистрирован на message-обработчики, поэтому
        # event здесь — Message. Работаем через getattr, а не isinstance:
        # так middleware проще тестировать фейковым событием без сети.
        user = getattr(event, "from_user", None)
        if user is None:
            return await handler(event, data)

        # Команды (/start, /help, /status...) и сообщения администратора
        # не ограничиваем: лимит — про «предложения», а не про все сообщения.
        if user.id == self._admin_id:
            return await handler(event, data)
        text = getattr(event, "text", None)
        if text and text.startswith("/"):
            return await handler(event, data)

        now = time.time()

        # Альбом: считаем только первое его сообщение. Остальные части
        # либо пропускаем без подсчёта (если первое прошло), либо молча
        # отбрасываем (если первое было заблокировано по лимиту) —
        # иначе альбом заблокированного пользователя протекал бы
        # в обработчик начиная со второй части.
        media_group_id = getattr(event, "media_group_id", None)
        group_key: tuple[int, str] | None = None
        if media_group_id:
            group_key = (user.id, media_group_id)
            seen = self._seen_groups.get(group_key)
            if seen is not None and now - seen[0] < _MEDIA_GROUP_MEMORY_SECONDS:
                return await handler(event, data) if seen[1] else None

        allowed = self._limiter.allow(user.id, now=now)

        if group_key is not None:
            self._seen_groups[group_key] = (now, allowed)
            self._prune_seen_groups(now)

        if allowed:
            return await handler(event, data)

        # Лимит исчерпан: вежливо отвечаем и не зовём обработчик.
        await event.answer(
            "⏳ Вы отправили слишком много предложений. "
            "Подождите немного и попробуйте ещё раз."
        )
        return None

    def _prune_seen_groups(self, now: float) -> None:
        """Периодически чистить память о старых альбомах, чтобы словарь не рос бесконечно."""
        if len(self._seen_groups) < 1000:
            return
        stale = [
            key
            for key, (ts, _allowed) in self._seen_groups.items()
            if now - ts >= _MEDIA_GROUP_MEMORY_SECONDS
        ]
        for key in stale:
            del self._seen_groups[key]
