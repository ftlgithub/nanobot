from __future__ import annotations

import json
from collections.abc import Iterator
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import ANY, AsyncMock, MagicMock

import pytest

import nanobot.webui.forking as forking
from nanobot.config.home import get_selected_home_path, set_home_path
from nanobot.fork.user_session import UserSessionMap


@pytest.fixture(autouse=True)
def _isolated_home(tmp_path: Path) -> Iterator[None]:
    previous = get_selected_home_path()
    home = tmp_path / "home"
    (home / "workspace").mkdir(parents=True)
    set_home_path(home)
    try:
        yield
    finally:
        set_home_path(previous)


@pytest.mark.parametrize(
    ("envelope", "detail"),
    [
        ({"source_chat_id": "bad/id", "before_user_index": 0}, "invalid source_chat_id"),
        ({"source_chat_id": "source", "before_user_index": True}, "invalid before_user_index"),
        ({"source_chat_id": "source", "before_user_index": -1}, "invalid before_user_index"),
    ],
)
@pytest.mark.asyncio
async def test_fork_handler_rejects_invalid_protocol_input(
    envelope: dict[str, object],
    detail: str,
) -> None:
    connection = object()
    channel = SimpleNamespace(
        send_webui_protocol_error=AsyncMock(),
        gateway=SimpleNamespace(session_manager=MagicMock()),
    )

    await forking.handle_webui_fork_chat(channel, connection, envelope, request_id="fork-request")

    channel.send_webui_protocol_error.assert_awaited_once_with(
        connection, detail, request_id="fork-request",
    )


@pytest.mark.asyncio
async def test_fork_handler_reports_unavailable_session_manager() -> None:
    connection = object()
    channel = SimpleNamespace(
        send_webui_protocol_error=AsyncMock(),
        gateway=SimpleNamespace(session_manager=None),
    )

    await forking.handle_webui_fork_chat(
        channel,
        connection,
        {"source_chat_id": "source", "before_user_index": 0},
        request_id="fork-request",
    )

    channel.send_webui_protocol_error.assert_awaited_once_with(
        connection,
        "session_manager_unavailable",
        request_id="fork-request",
    )


@pytest.mark.asyncio
async def test_fork_handler_maps_invalid_source_and_internal_failure_to_stable_errors(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    connection = object()
    channel = SimpleNamespace(
        send_webui_protocol_error=AsyncMock(),
        gateway=SimpleNamespace(session_manager=MagicMock()),
    )
    warning = MagicMock()
    monkeypatch.setattr(forking, "logger", SimpleNamespace(warning=warning))
    envelope = {"source_chat_id": "source", "before_user_index": 0}
    monkeypatch.setattr(forking, "create_webui_chat_fork", AsyncMock(return_value=None))

    await forking.handle_webui_fork_chat(channel, connection, envelope, request_id="fork-request")
    channel.send_webui_protocol_error.assert_awaited_once_with(
        connection,
        "invalid fork source or index",
        request_id="fork-request",
    )

    channel.send_webui_protocol_error.reset_mock()
    monkeypatch.setattr(
        forking,
        "create_webui_chat_fork",
        AsyncMock(side_effect=RuntimeError("broken transcript")),
    )
    await forking.handle_webui_fork_chat(channel, connection, envelope, request_id="fork-request")

    warning.assert_called_once_with("fork_chat failed: {}", ANY)
    channel.send_webui_protocol_error.assert_awaited_once_with(
        connection, "fork_chat_failed", request_id="fork-request",
    )


@pytest.mark.parametrize("with_display", [False, True])
async def test_fork_copies_prefix_and_boundary_in_the_session_transaction(history, monkeypatch, with_display):
    sessions = history.sessions
    source = sessions.get_or_create("websocket:source")
    source.metadata.update(title="source title", session_handle="original", webui=True)
    for number in range(3):
        source.add_message("user", f"question {number}")
        source.add_message("assistant", f"answer {number}")
    sessions.save(source)
    if with_display:
        for number in range(3):
            history.append(source.key, {"event": "user", "text": f"question {number}"})
            history.append(source.key, {"event": "message", "text": f"answer {number}"})
            history.append(source.key, {"event": "turn_end"})
    monkeypatch.setattr(forking.uuid, "uuid4", lambda: "fork-id")
    result = await forking.create_webui_chat_fork(sessions, source_chat_id="source", before_user_index=2, title="  Useful fork  ")
    assert result == ("fork-id", "websocket:fork-id")
    forked = await sessions.state.get(result[1])
    assert [message["content"] for message in forked.messages] == ["question 0", "answer 0", "question 1", "answer 1"]
    assert forked.metadata["title"] == "Useful fork"
    assert forked.metadata.get("session_handle") != "original"
    payload = history.build(forked.key)
    visible = [event["text"] for event in payload["events"] if "text" in event]
    assert visible == ["question 0", "answer 0", "question 1", "answer 1"]
    assert payload["fork_boundary_event_index"] == len(payload["events"])
    assert (await sessions.state.get(source.key)).messages == source.messages


async def test_fork_missing_source_leaves_no_partial_session(history):
    assert await forking.create_webui_chat_fork(history.sessions, source_chat_id="missing", before_user_index=1) is None
    assert await history.sessions.state.list_sessions() == []


def _seed_mapped_source(history, user_sessions: UserSessionMap, *, owner: str | None) -> str:
    source = history.sessions.get_or_create("websocket:source")
    source.add_message("user", "question")
    source.add_message("assistant", "answer")
    history.sessions.save(source)
    if owner is not None:
        user_sessions.associate(owner, source.key)
    return source.key


def _fork_channel(sessions, user_sessions: UserSessionMap, attach) -> SimpleNamespace:
    return SimpleNamespace(
        send_webui_protocol_error=AsyncMock(),
        gateway=SimpleNamespace(session_manager=sessions, user_sessions=user_sessions),
        attach_webui_fork=attach,
    )


def _map_entries(tmp_path: Path) -> dict[str, str]:
    path = tmp_path / "webui" / "user_session_map.json"
    if not path.exists():
        return {}
    payload = json.loads(path.read_text(encoding="utf-8"))
    assert isinstance(payload, dict)
    return payload


async def test_fork_chat_inherits_source_owner_not_requester(history, tmp_path: Path) -> None:
    user_sessions = UserSessionMap(tmp_path)
    source_key = _seed_mapped_source(history, user_sessions, owner="user-a")
    attached: dict[str, str | None] = {}

    async def record_attach(_connection, *, fork_id, fork_key, request_id=None):
        attached["key"] = fork_key
        attached["owner_when_attached"] = user_sessions.get_owner(fork_key)

    channel = _fork_channel(history.sessions, user_sessions, record_attach)

    await forking.handle_webui_fork_chat(
        channel,
        object(),
        {"source_chat_id": "source", "before_user_index": 1, "user_id": "user-b"},
    )

    channel.send_webui_protocol_error.assert_not_awaited()
    fork_key = attached["key"]
    assert fork_key is not None and fork_key != source_key
    assert attached["owner_when_attached"] == "user-a"
    assert user_sessions.get_owner(fork_key) == "user-a"
    assert user_sessions.get_owner(source_key) == "user-a"
    assert _map_entries(tmp_path) == {source_key: "user-a", fork_key: "user-a"}


async def test_fork_chat_from_unmapped_source_ignores_requester(history, tmp_path: Path) -> None:
    user_sessions = UserSessionMap(tmp_path)
    source_key = _seed_mapped_source(history, user_sessions, owner=None)
    attached: dict[str, str | None] = {}

    async def record_attach(_connection, *, fork_id, fork_key, request_id=None):
        attached["key"] = fork_key
        attached["owner_when_attached"] = user_sessions.get_owner(fork_key)

    channel = _fork_channel(history.sessions, user_sessions, record_attach)

    await forking.handle_webui_fork_chat(
        channel,
        object(),
        {"source_chat_id": "source", "before_user_index": 1, "user_id": "user-a"},
    )

    channel.send_webui_protocol_error.assert_not_awaited()
    assert attached["owner_when_attached"] is None
    assert user_sessions.get_owner(source_key) is None
    assert _map_entries(tmp_path) == {}


async def test_fork_chat_failure_writes_no_mapping(history, tmp_path: Path, monkeypatch) -> None:
    user_sessions = UserSessionMap(tmp_path)
    source_key = _seed_mapped_source(history, user_sessions, owner="user-a")
    channel = _fork_channel(history.sessions, user_sessions, AsyncMock())
    monkeypatch.setattr(
        forking,
        "create_webui_chat_fork",
        AsyncMock(side_effect=RuntimeError("broken transcript")),
    )

    await forking.handle_webui_fork_chat(
        channel,
        object(),
        {"source_chat_id": "source", "before_user_index": 1, "user_id": "user-b"},
    )

    channel.send_webui_protocol_error.assert_awaited_once()
    channel.attach_webui_fork.assert_not_awaited()
    assert _map_entries(tmp_path) == {source_key: "user-a"}
