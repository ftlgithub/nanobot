from __future__ import annotations

import pytest

from nanobot.fork.nav_ack import ensure_nav_id, handle_nav_ack


class _Transport:
    def __init__(self) -> None:
        self.events: list[tuple[str, dict]] = []

    def webui_subscribers(self, chat_id: str) -> tuple[object, ...]:
        return (object(),)

    async def webui_send_event(self, connection: object, event: str, **fields: object) -> None:
        self.events.append((event, dict(fields)))


class _Router:
    def __init__(self) -> None:
        self._transport = _Transport()


def test_ensure_nav_id_preserves_existing_id() -> None:
    data = {"action": "navigate", "payload": {"route": "/buz/report"}, "nav_id": "keep"}
    assert ensure_nav_id(data) is data


def test_ensure_nav_id_adds_unique_id() -> None:
    first = ensure_nav_id({"action": "navigate", "payload": {"route": "/buz/report"}})
    second = ensure_nav_id({"action": "navigate", "payload": {"route": "/buz/report"}})
    assert isinstance(first["nav_id"], str) and first["nav_id"]
    assert isinstance(second["nav_id"], str) and second["nav_id"]
    assert first["nav_id"] != second["nav_id"]
    assert first["action"] == "navigate"


@pytest.mark.asyncio
async def test_nav_ack_ok_does_not_send_failure_message() -> None:
    router = _Router()
    handled = await handle_nav_ack(
        router,
        object(),
        {
            "type": "navigation_ack",
            "payload": {
                "nav_id": "nav-1",
                "chat_id": "chat-1",
                "status": "ok",
                "route": "/buz/report",
            },
        },
    )
    assert handled is True
    assert router._transport.events == []


@pytest.mark.asyncio
async def test_nav_ack_failed_sends_visible_navigation_failure() -> None:
    router = _Router()
    handled = await handle_nav_ack(
        router,
        object(),
        {
            "type": "navigation_ack",
            "payload": {
                "nav_id": "nav-2",
                "chat_id": "chat-2",
                "status": "failed",
                "route": "/buz/report",
                "detail": "route mismatch",
            },
        },
    )
    assert handled is True
    assert len(router._transport.events) == 1
    event, fields = router._transport.events[0]
    assert event == "message"
    assert fields["chat_id"] == "chat-2"
    assert "导航失败" in fields["text"]
    assert "route mismatch" in fields["text"]


@pytest.mark.asyncio
async def test_non_ack_envelope_is_not_handled() -> None:
    router = _Router()
    assert await handle_nav_ack(router, object(), {"type": "message"}) is False
    assert router._transport.events == []


@pytest.mark.asyncio
async def test_malformed_ack_is_consumed_without_failure_message() -> None:
    router = _Router()
    assert await handle_nav_ack(router, object(), {"type": "navigation_ack", "payload": {}}) is True
    assert router._transport.events == []
