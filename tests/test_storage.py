"""Тесты очереди модерации в SQLite."""

from __future__ import annotations

import asyncio

from app.storage import Storage


def _run(coro):
    return asyncio.run(coro)


def test_add_get_and_claim(tmp_path):
    async def scenario():
        storage = Storage(str(tmp_path / "bot.db"))
        await storage.init()

        sugg_id = await storage.add_suggestion(
            user_id=111,
            username="alice",
            full_name="Alice",
            chat_id=111,
            content_type="text",
            message_ids=[10],
            media_group_id=None,
            items=[{"message_id": 10, "content_type": "text", "text": "привет"}],
        )
        assert sugg_id >= 1

        suggestion = await storage.get_suggestion(sugg_id)
        assert suggestion is not None
        assert suggestion.status == "pending"
        assert suggestion.user_id == 111
        assert suggestion.message_ids == (10,)
        assert suggestion.items[0]["text"] == "привет"

        assert await storage.count_pending() == 1

        # Первое решение «забирает» предложение...
        assert await storage.claim_for_review(sugg_id, "approved", reviewed_by=999)
        # ...повторное (двойное нажатие кнопки) — нет: второй публикации не будет.
        assert not await storage.claim_for_review(sugg_id, "approved", reviewed_by=999)
        assert not await storage.claim_for_review(sugg_id, "rejected", reviewed_by=999)

        stored = await storage.get_suggestion(sugg_id)
        assert stored is not None and stored.status == "approved"
        assert await storage.count_pending() == 0
        assert await storage.count_by_status("approved") == 1

    _run(scenario())


def test_reset_to_pending_after_failed_publish(tmp_path):
    async def scenario():
        storage = Storage(str(tmp_path / "bot.db"))
        await storage.init()
        sugg_id = await storage.add_suggestion(
            user_id=1,
            username=None,
            full_name=None,
            chat_id=1,
            content_type="text",
            message_ids=[1],
            media_group_id=None,
            items=[{"message_id": 1, "content_type": "text"}],
        )
        assert await storage.claim_for_review(sugg_id, "approved", 999)
        await storage.reset_to_pending(sugg_id)

        suggestion = await storage.get_suggestion(sugg_id)
        assert suggestion is not None
        assert suggestion.status == "pending"
        assert await storage.count_pending() == 1

    _run(scenario())


def test_list_pending_and_missing(tmp_path):
    async def scenario():
        storage = Storage(str(tmp_path / "bot.db"))
        await storage.init()
        assert await storage.get_suggestion(424242) is None

        for i in range(3):
            await storage.add_suggestion(
                user_id=1,
                username=None,
                full_name=None,
                chat_id=1,
                content_type="photo",
                message_ids=[i],
                media_group_id=None,
                items=[{"message_id": i, "content_type": "photo", "file_id": "f"}],
            )
        pending = await storage.list_pending(limit=2)
        assert len(pending) == 2
        assert pending[0].id < pending[1].id  # старые сверху

    _run(scenario())
