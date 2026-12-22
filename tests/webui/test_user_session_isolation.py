from __future__ import annotations

import asyncio
import json
from collections.abc import AsyncIterator, Iterator
from dataclasses import dataclass
from pathlib import Path
from types import SimpleNamespace
from typing import Any
from unittest.mock import AsyncMock, MagicMock

import pytest
from websockets.datastructures import Headers
from websockets.http11 import Request

from nanobot.bus.queue import MessageBus
from nanobot.channels.websocket.runtime import WebSocketChannel, WebSocketConfig
from nanobot.config.home import get_selected_home_path, set_home_path
from nanobot.cron.service import CronService
from nanobot.cron.types import CronSchedule
from nanobot.fork.user_session import get_instance
from nanobot.session.manager import SessionManager
from nanobot.webui.gateway_services import (
    GatewayServices,
    build_gateway_services,
    prune_user_session_map,
)

_MISSING = object()


@pytest.fixture(autouse=True)
def isolated_home(tmp_path: Path) -> Iterator[Path]:
    previous = get_selected_home_path()
    home = tmp_path / "home"
    (home / "workspace").mkdir(parents=True)
    set_home_path(home)
    try:
        yield home
    finally:
        set_home_path(previous)


@dataclass
class SessionGateway:
    data_dir: Path
    workspace: Path
    sessions: SessionManager
    services: GatewayServices
    channel: WebSocketChannel
    connection: Any
    headers: Headers

    @property
    def map_path(self) -> Path:
        return self.data_dir / "webui" / "user_session_map.json"

    def read_map(self) -> dict[str, str]:
        payload = json.loads(self.map_path.read_text(encoding="utf-8"))
        assert isinstance(payload, dict)
        return payload


def _build_gateway(
    tmp_path: Path,
    *,
    name: str = "instance",
    cron_service: CronService | None = None,
) -> SessionGateway:
    data_dir = tmp_path / name
    workspace = tmp_path / f"{name}-workspace"
    workspace.mkdir(parents=True, exist_ok=True)
    sessions = SessionManager(workspace, sessions_root=data_dir / "sessions")
    bus = MessageBus()
    config = WebSocketConfig(token="synthetic-bootstrap", allow_from=["*"])
    services = build_gateway_services(
        config=config,
        bus=bus,
        session_manager=sessions,
        static_dist_path=None,
        workspace_path=workspace,
        default_restrict_to_workspace=True,
        config_path=data_dir / "config.json",
        runtime_model_name=None,
        runtime_surface="gateway",
        runtime_capabilities_overrides=None,
        cron_service=cron_service,
    )
    channel = WebSocketChannel(config, bus, gateway=services)
    connection = MagicMock()
    connection.send = AsyncMock()
    connection.request = Request("/", Headers())
    connection.remote_address = ("127.0.0.1", 12345)
    token = services.tokens.issue_token(60, audience="webui")
    assert channel._authorize_websocket_handshake(connection, {"token": [token]}) is None
    api_token = services.tokens.issue_api_token(60)
    headers = Headers({"Authorization": f"Bearer {api_token}"})
    return SessionGateway(
        data_dir=data_dir,
        workspace=workspace,
        sessions=sessions,
        services=services,
        channel=channel,
        connection=connection,
        headers=headers,
    )


async def _close_gateway(gateway: SessionGateway) -> None:
    await gateway.channel._commands.close()
    await gateway.sessions.state.aclose()


@pytest.fixture
async def gateway(tmp_path: Path) -> AsyncIterator[SessionGateway]:
    instance = _build_gateway(tmp_path)
    try:
        yield instance
    finally:
        await _close_gateway(instance)


def _events(connection: Any) -> list[dict[str, Any]]:
    return [json.loads(call.args[0]) for call in connection.send.await_args_list]


async def _wait_event(
    connection: Any,
    event: str,
    *,
    since: int = 0,
    timeout: float = 2.0,
) -> dict[str, Any]:
    deadline = asyncio.get_running_loop().time() + timeout
    while True:
        for payload in _events(connection)[since:]:
            if payload.get("event") == event:
                return payload
        if asyncio.get_running_loop().time() >= deadline:
            raise AssertionError(f"timed out waiting for {event!r} event")
        await asyncio.sleep(0.01)


async def _new_chat(
    gateway: SessionGateway,
    user_id: Any = _MISSING,
    **fields: Any,
) -> str:
    before = len(_events(gateway.connection))
    envelope: dict[str, Any] = {"type": "new_chat", **fields}
    if user_id is not _MISSING:
        envelope["user_id"] = user_id
    await gateway.channel._dispatch_envelope(gateway.connection, "webui-client", envelope)
    attached = await _wait_event(gateway.connection, "attached", since=before)
    return str(attached["chat_id"])


async def _persist_session(
    gateway: SessionGateway,
    chat_id: str,
    *,
    title: str,
) -> str:
    key = f"websocket:{chat_id}"
    await gateway.sessions.state.get(key)
    await gateway.sessions.state.update_metadata(key, {"title": title})
    return key


def _list_path(query: str = "") -> str:
    return f"/api/sessions{query}"


async def _get_json(gateway: SessionGateway, path: str) -> dict[str, Any]:
    response = await gateway.services.http.dispatch(
        SimpleNamespace(remote_address=("127.0.0.1", 12345)),
        Request(path, gateway.headers),
    )
    assert response is not None
    assert response.status_code == 200
    return json.loads(response.body)


async def _mutate(
    gateway: SessionGateway,
    action: str,
    payload: dict[str, Any],
) -> Any:
    return await gateway.services.http.dispatch_webui_mutation(
        gateway.connection, action, payload,
    )


@pytest.mark.asyncio
async def test_new_chat_with_user_id_maps_session_in_instance_data_dir(
    tmp_path: Path,
) -> None:
    data_dir = tmp_path / "instance"
    cached = get_instance(data_dir)
    gateway = _build_gateway(tmp_path)
    try:
        chat_id = await _new_chat(gateway, "user-a")

        key = f"websocket:{chat_id}"
        assert gateway.map_path == data_dir / "webui" / "user_session_map.json"
        assert gateway.read_map() == {key: "user-a"}
        assert cached.get_owner(key) == "user-a"
    finally:
        await _close_gateway(gateway)


@pytest.mark.asyncio
@pytest.mark.parametrize("user_id", [_MISSING, "", None, 123, ["user-a"], {"id": "user-a"}])
async def test_new_chat_without_nonempty_string_user_id_stays_unmapped(
    gateway: SessionGateway,
    user_id: Any,
) -> None:
    chat_id = await _new_chat(gateway, user_id)
    assert not gateway.map_path.exists()
    key = await _persist_session(gateway, chat_id, title="legacy")

    for owner in ("user-a", "user-b"):
        body = await _get_json(gateway, _list_path(f"?user_id={owner}"))
        assert key in {row["key"] for row in body["sessions"]}


async def _seed_three_sessions(gateway: SessionGateway) -> tuple[str, str, str]:
    key_a = await _persist_session(
        gateway, await _new_chat(gateway, "user-a"), title="session a",
    )
    key_b = await _persist_session(
        gateway, await _new_chat(gateway, "user-b"), title="session b",
    )
    key_legacy = await _persist_session(
        gateway, await _new_chat(gateway), title="session legacy",
    )
    return key_a, key_b, key_legacy


@pytest.mark.asyncio
async def test_sessions_list_filters_by_user_id_and_preserves_response_shape(
    gateway: SessionGateway,
) -> None:
    key_a, key_b, key_legacy = await _seed_three_sessions(gateway)
    unfiltered = await _get_json(gateway, _list_path())
    assert set(unfiltered) == {"sessions"}
    assert {row["key"] for row in unfiltered["sessions"]} == {key_a, key_b, key_legacy}

    def assert_visible(body: dict[str, Any], expected: set[str]) -> None:
        assert set(body) == {"sessions"}
        assert [row["key"] for row in body["sessions"]] == [
            row["key"] for row in unfiltered["sessions"] if row["key"] in expected
        ]
        assert body["sessions"] == [
            row for row in unfiltered["sessions"] if row["key"] in expected
        ]

    assert_visible(
        await _get_json(gateway, _list_path("?user_id=user-a")),
        {key_a, key_legacy},
    )
    assert_visible(
        await _get_json(gateway, _list_path("?user_id=user-b")),
        {key_b, key_legacy},
    )
    for query in ("", "?user_id="):
        assert_visible(await _get_json(gateway, _list_path(query)), {
            key_a, key_b, key_legacy,
        })


@pytest.mark.asyncio
async def test_sessions_list_filters_in_allocated_and_snapshot_render_branches(
    gateway: SessionGateway,
) -> None:
    key_a, key_b, key_legacy = await _seed_three_sessions(gateway)

    allocated = await _get_json(gateway, _list_path("?user_id=user-a"))
    assert [row["key"] for row in allocated["sessions"]] == [
        row["key"]
        for row in (await _get_json(gateway, _list_path()))["sessions"]
        if row["key"] in {key_a, key_legacy}
    ]
    metadata = await gateway.sessions.state.read_metadata(key_a)
    assert metadata is not None and metadata["metadata"].get("session_handle")

    snapshot = await _get_json(gateway, _list_path("?user_id=user-b"))
    assert [row["key"] for row in snapshot["sessions"]] == [
        row["key"]
        for row in (await _get_json(gateway, _list_path()))["sessions"]
        if row["key"] in {key_b, key_legacy}
    ]


@pytest.mark.asyncio
async def test_new_chat_user_id_is_visible_only_to_owner_in_list(
    gateway: SessionGateway,
) -> None:
    key = await _persist_session(
        gateway, await _new_chat(gateway, "user-a"), title="owned",
    )

    owner_list = await _get_json(gateway, _list_path("?user_id=user-a"))
    other_list = await _get_json(gateway, _list_path("?user_id=user-b"))

    assert [row["key"] for row in owner_list["sessions"]] == [key]
    assert other_list["sessions"] == []


@pytest.mark.asyncio
async def test_delete_mapped_session_clears_mapping_and_list_visibility(
    gateway: SessionGateway,
) -> None:
    doomed = await _persist_session(
        gateway, await _new_chat(gateway, "user-a"), title="doomed",
    )
    kept = await _persist_session(
        gateway, await _new_chat(gateway, "user-a"), title="kept",
    )
    assert gateway.read_map() == {doomed: "user-a", kept: "user-a"}

    result = await _mutate(gateway, "session.delete", {"key": doomed})

    assert result.status_code == 200
    assert result.result == {"deleted": True}
    assert gateway.read_map() == {kept: "user-a"}
    assert get_instance(gateway.data_dir).get_owner(doomed) is None
    owner_list = await _get_json(gateway, _list_path("?user_id=user-a"))
    other_list = await _get_json(gateway, _list_path("?user_id=user-b"))
    assert [row["key"] for row in owner_list["sessions"]] == [kept]
    assert other_list["sessions"] == []
    stable = await _get_json(gateway, _list_path())
    assert [row["key"] for row in stable["sessions"]] == [kept]


@pytest.mark.asyncio
async def test_delete_blocked_by_automation_keeps_mapping(tmp_path: Path) -> None:
    cron = CronService(tmp_path / "cron" / "jobs.json")
    gateway = _build_gateway(tmp_path, cron_service=cron)
    try:
        chat_id = await _new_chat(gateway, "user-a")
        key = await _persist_session(gateway, chat_id, title="guarded")
        cron.add_job(
            name="Daily check",
            schedule=CronSchedule(kind="every", every_ms=86_400_000),
            message="Check the repo",
            session_key=key,
            origin_channel="websocket",
            origin_chat_id=chat_id,
        )

        result = await _mutate(gateway, "session.delete", {"key": key})

        assert result.status_code == 200
        assert result.result["deleted"] is False
        assert result.result["blocked_by_automations"] is True
        assert gateway.read_map() == {key: "user-a"}
        owner_list = await _get_json(gateway, _list_path("?user_id=user-a"))
        other_list = await _get_json(gateway, _list_path("?user_id=user-b"))
        assert [row["key"] for row in owner_list["sessions"]] == [key]
        assert other_list["sessions"] == []
    finally:
        await _close_gateway(gateway)


@pytest.mark.asyncio
async def test_new_temporary_chat_with_user_id_stays_transient_and_unmapped(
    gateway: SessionGateway,
) -> None:
    legacy = await _persist_session(
        gateway, await _new_chat(gateway), title="legacy",
    )
    before = len(_events(gateway.connection))
    await gateway.channel._dispatch_envelope(
        gateway.connection,
        "webui-client",
        {"type": "new_temporary_chat", "user_id": "user-a"},
    )
    attached = await _wait_event(gateway.connection, "attached", since=before)
    assert attached["temporary"] is True
    temporary = f"websocket:{attached['chat_id']}"

    assert not gateway.map_path.exists()
    assert get_instance(gateway.data_dir).get_owner(temporary) is None
    for query in ("", "?user_id=user-a", "?user_id=user-b"):
        body = await _get_json(gateway, _list_path(query))
        assert {row["key"] for row in body["sessions"]} == {legacy}


@pytest.mark.asyncio
async def test_different_data_dirs_do_not_share_session_mappings(tmp_path: Path) -> None:
    gateway_a = _build_gateway(tmp_path, name="instance-a")
    gateway_b = _build_gateway(tmp_path, name="instance-b")
    try:
        key = await _persist_session(
            gateway_a, await _new_chat(gateway_a, "user-a"), title="owned in a",
        )
        await gateway_b.sessions.state.get(key)
        await gateway_b.sessions.state.update_metadata(key, {"title": "unmapped in b"})

        assert gateway_a.read_map() == {key: "user-a"}
        assert not gateway_b.map_path.exists()
        assert get_instance(gateway_b.data_dir).get_owner(key) is None

        hidden_in_a = await _get_json(gateway_a, _list_path("?user_id=user-b"))
        visible_in_b = await _get_json(gateway_b, _list_path("?user_id=user-b"))
        assert hidden_in_a["sessions"] == []
        assert [row["key"] for row in visible_in_b["sessions"]] == [key]
    finally:
        await _close_gateway(gateway_b)
        await _close_gateway(gateway_a)


@pytest.mark.asyncio
async def test_delete_unpersisted_mapped_chat_clears_mapping(
    gateway: SessionGateway,
) -> None:
    chat_id = await _new_chat(gateway, "user-a")
    key = f"websocket:{chat_id}"
    assert gateway.read_map() == {key: "user-a"}

    result = await _mutate(gateway, "session.delete", {"key": key})

    assert result.status_code == 200
    assert result.result == {"deleted": True}
    assert gateway.read_map() == {}


async def _fork_chat(
    gateway: SessionGateway,
    source_chat_id: str,
    user_id: Any = _MISSING,
) -> str:
    before = len(_events(gateway.connection))
    envelope: dict[str, Any] = {
        "type": "fork_chat",
        "source_chat_id": source_chat_id,
        "before_user_index": 1,
    }
    if user_id is not _MISSING:
        envelope["user_id"] = user_id
    await gateway.channel._dispatch_envelope(gateway.connection, "webui-client", envelope)
    attached = await _wait_event(gateway.connection, "attached", since=before)
    return f"websocket:{attached['chat_id']}"


async def _seed_forkable_source(
    gateway: SessionGateway,
    user_id: Any = _MISSING,
) -> str:
    key = await _persist_session(
        gateway, await _new_chat(gateway, user_id), title="fork source",
    )
    await gateway.sessions.state.import_messages(
        key,
        [
            {"role": "user", "content": "question"},
            {"role": "assistant", "content": "answer"},
        ],
    )
    return key


def _chat_id(key: str) -> str:
    assert key.startswith("websocket:")
    return key.removeprefix("websocket:")


@pytest.mark.asyncio
async def test_fork_chat_inherits_source_owner_not_requester(
    gateway: SessionGateway,
) -> None:
    source_key = await _seed_forkable_source(gateway, "user-a")

    fork_key = await _fork_chat(gateway, _chat_id(source_key), user_id="user-b")

    assert gateway.read_map() == {source_key: "user-a", fork_key: "user-a"}
    owner_list = await _get_json(gateway, _list_path("?user_id=user-a"))
    other_list = await _get_json(gateway, _list_path("?user_id=user-b"))
    assert {row["key"] for row in owner_list["sessions"]} == {source_key, fork_key}
    assert other_list["sessions"] == []


@pytest.mark.asyncio
async def test_fork_chat_from_unmapped_source_stays_legacy(
    gateway: SessionGateway,
) -> None:
    source_key = await _seed_forkable_source(gateway)

    fork_key = await _fork_chat(gateway, _chat_id(source_key), user_id="user-a")

    assert not gateway.map_path.exists()
    for owner in ("user-a", "user-b"):
        body = await _get_json(gateway, _list_path(f"?user_id={owner}"))
        assert {row["key"] for row in body["sessions"]} == {source_key, fork_key}


@pytest.mark.asyncio
async def test_delete_forked_chat_clears_only_fork_mapping(
    gateway: SessionGateway,
) -> None:
    source_key = await _seed_forkable_source(gateway, "user-a")
    fork_key = await _fork_chat(gateway, _chat_id(source_key))

    result = await _mutate(gateway, "session.delete", {"key": fork_key})

    assert result.result == {"deleted": True}
    assert gateway.read_map() == {source_key: "user-a"}
    owner_list = await _get_json(gateway, _list_path("?user_id=user-a"))
    other_list = await _get_json(gateway, _list_path("?user_id=user-b"))
    assert [row["key"] for row in owner_list["sessions"]] == [source_key]
    assert other_list["sessions"] == []


@pytest.mark.asyncio
async def test_startup_gc_prunes_stale_mappings_after_archive_import(
    gateway: SessionGateway,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr("nanobot.config.paths.get_data_dir", lambda: gateway.data_dir)
    archived_key = await _persist_session(
        gateway, await _new_chat(gateway, "user-a"), title="archived",
    )
    live_key = await _persist_session(
        gateway, await _new_chat(gateway, "user-a"), title="live",
    )
    stale_key = "websocket:gone"
    get_instance(gateway.data_dir).associate("user-a", stale_key)
    sidebar = gateway.data_dir / "webui" / "sidebar-state.json"
    sidebar.parent.mkdir(parents=True, exist_ok=True)
    sidebar.write_text(json.dumps({"archived_keys": [archived_key]}), encoding="utf-8")

    await prune_user_session_map(gateway.sessions, data_dir=gateway.data_dir)

    assert await gateway.sessions.state.archived_keys() == [archived_key]
    assert gateway.read_map() == {archived_key: "user-a", live_key: "user-a"}


@pytest.mark.asyncio
async def test_startup_gc_failure_keeps_map_and_does_not_block(
    gateway: SessionGateway,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr("nanobot.config.paths.get_data_dir", lambda: gateway.data_dir)
    live_key = await _persist_session(
        gateway, await _new_chat(gateway, "user-a"), title="live",
    )
    stale_key = "websocket:gone"
    get_instance(gateway.data_dir).associate("user-a", stale_key)
    sidebar = gateway.data_dir / "webui" / "sidebar-state.json"
    sidebar.parent.mkdir(parents=True, exist_ok=True)
    sidebar.write_text("{not json", encoding="utf-8")
    warning = MagicMock()

    await prune_user_session_map(
        gateway.sessions,
        data_dir=gateway.data_dir,
        logger=SimpleNamespace(warning=warning),
    )

    warning.assert_called_once()
    assert gateway.read_map() == {live_key: "user-a", stale_key: "user-a"}
    assert {row["key"] for row in await gateway.sessions.state.list_sessions()} == {
        live_key,
    }
