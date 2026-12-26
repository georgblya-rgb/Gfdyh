"""Тесты антиспама: RateLimiter (чистая логика) и RateLimitMiddleware."""

from __future__ import annotations

import asyncio
from types import SimpleNamespace

from app.middlewares import RateLimiter, RateLimitMiddleware

ADMIN_ID = 999


def test_rate_limiter_sliding_window():
    limiter = RateLimiter(limit=3, window=3600)
    t0 = 1_000_000.0
    assert limiter.allow(1, now=t0)
    assert limiter.allow(1, now=t0 + 10)
    assert limiter.allow(1, now=t0 + 20)
    # Четвёртое за час — нельзя.
    assert not limiter.allow(1, now=t0 + 30)
    assert limiter.remaining(1, now=t0 + 30) == 0
    # Другой пользователь не затронут.
    assert limiter.allow(2, now=t0 + 30)
    # Через час с начала окна первое событие «выкатилось» — снова можно.
    assert limiter.allow(1, now=t0 + 3601)


class _FakeEvent:
    def __init__(self, user_id: int, text: str | None = None, media_group_id=None):
        self.from_user = SimpleNamespace(id=user_id)
        self.text = text
        self.media_group_id = media_group_id
        self.answers: list[str] = []

    async def answer(self, text):
        self.answers.append(text)


def _run(coro):
    return asyncio.run(coro)


async def _handler(event, data):
    return "handled"


def test_middleware_blocks_after_limit():
    middleware = RateLimitMiddleware(RateLimiter(limit=2, window=3600), ADMIN_ID)

    async def scenario():
        assert await middleware(_handler, _FakeEvent(1, "привет"), {}) == "handled"
        assert await middleware(_handler, _FakeEvent(1, "ещё"), {}) == "handled"
        blocked = _FakeEvent(1, "третье лишнее")
        assert await middleware(_handler, blocked, {}) is None
        assert blocked.answers and "слишком много" in blocked.answers[0]

    _run(scenario())


def test_middleware_exempts_commands_and_admin():
    middleware = RateLimitMiddleware(RateLimiter(limit=1, window=3600), ADMIN_ID)

    async def scenario():
        for _ in range(5):
            assert await middleware(_handler, _FakeEvent(1, "/start"), {}) == "handled"
            assert (
                await middleware(_handler, _FakeEvent(ADMIN_ID, "пост"), {})
                == "handled"
            )

    _run(scenario())


def test_middleware_blocked_album_does_not_leak_pieces():
    # Регрессия: если первое сообщение альбома заблокировано по лимиту,
    # остальные части альбома НЕ должны попадать в обработчик.
    middleware = RateLimitMiddleware(RateLimiter(limit=1, window=3600), ADMIN_ID)

    async def scenario():
        # Исчерпываем лимит обычным сообщением.
        assert await middleware(_handler, _FakeEvent(1, "первое"), {}) == "handled"
        # Альбом целиком заблокирован: первое сообщение — с ответом,
        # остальные отбрасываются молча (без спама ответами).
        first = _FakeEvent(1, None, media_group_id="album-blocked")
        assert await middleware(_handler, first, {}) is None
        assert len(first.answers) == 1
        for _ in range(2):
            piece = _FakeEvent(1, None, media_group_id="album-blocked")
            assert await middleware(_handler, piece, {}) is None
            assert piece.answers == []

    _run(scenario())


def test_middleware_counts_album_as_one():
    middleware = RateLimitMiddleware(RateLimiter(limit=1, window=3600), ADMIN_ID)

    async def scenario():
        # Три части одного альбома проходят, хотя лимит = 1.
        for _ in range(3):
            event = _FakeEvent(1, None, media_group_id="album-123")
            assert await middleware(_handler, event, {}) == "handled"
        # А вот следующее отдельное сообщение — уже сверх лимита.
        blocked = _FakeEvent(1, "отдельное сообщение")
        assert await middleware(_handler, blocked, {}) is None

    _run(scenario())
