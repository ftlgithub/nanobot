from __future__ import annotations

import asyncio
import json
import os
import re
import socket
import subprocess
import sys
import time
from collections.abc import AsyncIterator, Iterator
from contextlib import asynccontextmanager
from dataclasses import dataclass
from pathlib import Path
from types import SimpleNamespace
from typing import Any
from unittest.mock import AsyncMock, MagicMock

import httpx
import pytest
import websockets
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


_REPO_ROOT = Path(__file__).resolve().parents[2]
_FORK_HOOK_ID_RE = re.compile(r"#\s*FORK-HOOK:\s*([A-Za-z0-9_.-]+)")
_DECLARED_HOOK_COUNT_RE = re.compile(r"exactly(?:\s+the)?\s+\*{0,2}(\d+)\*{0,2}\s+sites?")


def _git_grep_fork_hook_ids() -> list[str]:
    completed = subprocess.run(
        ["git", "grep", "-n", "FORK-HOOK:", "--", "nanobot"],
        cwd=_REPO_ROOT,
        capture_output=True,
        text=True,
        check=False,
    )
    assert completed.returncode == 0, (
        "`git grep \"FORK-HOOK:\" -- nanobot` failed; the doc count assertion needs a git "
        f"checkout of the repository.\nstdout: {completed.stdout}\nstderr: {completed.stderr}"
    )
    ids: list[str] = []
    for line in completed.stdout.splitlines():
        match = _FORK_HOOK_ID_RE.search(line)
        assert match is not None, f"FORK-HOOK line has no hook id: {line}"
        ids.append(match.group(1))
    return ids


def test_fork_integration_docs_declare_the_wired_hook_count() -> None:
    doc = (_REPO_ROOT / "docs" / "fork-integration.md").read_text(encoding="utf-8")
    wired = _git_grep_fork_hook_ids()
    actual = len(wired)
    declared = [int(count) for count in _DECLARED_HOOK_COUNT_RE.findall(doc)]

    assert len(declared) == 2, (
        "docs/fork-integration.md must state the hook count in both the hook inventory and "
        f"the rebase checklist ('exactly N sites'); found {declared}."
    )
    assert declared == [actual, actual], (
        f"docs/fork-integration.md declares {declared} hooks, but "
        f"`git grep \"FORK-HOOK:\" -- nanobot` counts {actual}. Update the hook inventory "
        "and the rebase checklist together and add or remove the matching table rows."
    )

    missing = sorted({hook for hook in wired if f"`{hook}`" not in doc})
    assert missing == [], (
        "docs/fork-integration.md hook inventory is missing wired hook ids: "
        f"{', '.join(missing)}. Add one table row per id with its file, anchor and purpose."
    )


_E2E_BOOTSTRAP_SECRET = "isolation-e2e-secret"


@dataclass
class _E2ELayout:
    root: Path
    home: Path
    workspace: Path
    data_dir: Path
    config_path: Path
    log_path: Path
    ws_port: int
    gateway_port: int


@dataclass
class _E2EGateway:
    layout: _E2ELayout
    process: subprocess.Popen[bytes]
    base_url: str
    api_token: str

    @property
    def map_path(self) -> Path:
        return self.layout.data_dir / "webui" / "user_session_map.json"

    def read_map(self) -> dict[str, str]:
        payload = json.loads(self.map_path.read_text(encoding="utf-8"))
        assert isinstance(payload, dict)
        return payload

    def sessions(self, query: str = "") -> dict[str, Any]:
        response = httpx.get(
            f"{self.base_url}/api/sessions{query}",
            headers={"Authorization": f"Bearer {self.api_token}"},
            timeout=10.0,
            trust_env=False,
        )
        response.raise_for_status()
        return response.json()

    def keys(self, query: str = "") -> set[str]:
        return {row["key"] for row in self.sessions(query)["sessions"]}


def _e2e_free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        sock.bind(("127.0.0.1", 0))
        return int(sock.getsockname()[1])


def _e2e_layout(tmp_path: Path, name: str = "gateway") -> _E2ELayout:
    root = tmp_path / name
    home = root / "home"
    workspace = root / "workspace"
    workspace.mkdir(parents=True, exist_ok=True)
    layout = _E2ELayout(
        root=root,
        home=home,
        workspace=workspace,
        data_dir=home,
        config_path=home / "config.json",
        log_path=root / "gateway.log",
        ws_port=_e2e_free_port(),
        gateway_port=_e2e_free_port(),
    )
    config = {
        "agents": {
            "defaults": {
                "workspace": str(workspace),
                "provider": "custom",
                "model": "custom/smoke-model",
                "maxToolIterations": 1,
                "dream": {"enabled": False},
            }
        },
        "providers": {
            "custom": {"apiKey": "smoke-no-external-call", "apiBase": "http://127.0.0.1:9/v1"}
        },
        "channels": {
            "websocket": {
                "enabled": True,
                "host": "127.0.0.1",
                "port": layout.ws_port,
                "allowFrom": ["*"],
                "tokenIssueSecret": _E2E_BOOTSTRAP_SECRET,
            }
        },
        "gateway": {"host": "127.0.0.1", "port": layout.gateway_port, "heartbeat": {"enabled": False}},
    }
    layout.config_path.parent.mkdir(parents=True, exist_ok=True)
    layout.config_path.write_text(json.dumps(config), encoding="utf-8")
    return layout


def _e2e_bootstrap(layout: _E2ELayout) -> dict[str, Any]:
    deadline = time.monotonic() + 30
    last_error: Exception | None = None
    while time.monotonic() < deadline:
        try:
            response = httpx.get(
                f"http://127.0.0.1:{layout.ws_port}/webui/bootstrap",
                headers={"X-Nanobot-Auth": _E2E_BOOTSTRAP_SECRET},
                timeout=5.0,
                trust_env=False,
            )
            response.raise_for_status()
            return response.json()
        except (httpx.HTTPError, OSError) as exc:
            last_error = exc
            time.sleep(0.2)
    logs = layout.log_path.read_text(encoding="utf-8", errors="replace")
    raise AssertionError(f"gateway did not start; last_error={last_error!r}\n{logs}")


def _start_e2e_gateway(layout: _E2ELayout) -> _E2EGateway:
    env = {**os.environ, "HOME": str(layout.home), "PYTHONPATH": str(_REPO_ROOT)}
    log_file = layout.log_path.open("wb")
    try:
        process = subprocess.Popen(
            [
                sys.executable,
                "-m",
                "nanobot",
                "--home",
                str(layout.home),
                "gateway",
                "--config",
                str(layout.config_path),
            ],
            cwd=_REPO_ROOT,
            stdout=log_file,
            stderr=subprocess.STDOUT,
            env=env,
            creationflags=subprocess.CREATE_NEW_PROCESS_GROUP if sys.platform == "win32" else 0,
        )
    finally:
        log_file.close()
    try:
        bootstrap = _e2e_bootstrap(layout)
    except BaseException:
        _stop_e2e_gateway(process)
        raise
    return _E2EGateway(
        layout=layout,
        process=process,
        base_url=f"http://127.0.0.1:{layout.ws_port}",
        api_token=bootstrap["api_token"],
    )


def _stop_e2e_gateway(process: subprocess.Popen[bytes]) -> None:
    if process.poll() is not None:
        return
    process.terminate()
    try:
        process.wait(timeout=30)
    except subprocess.TimeoutExpired:
        process.kill()
        process.wait(timeout=10)
        pytest.fail("gateway did not shut down within 30s")


async def _recv_until(ws: Any, event: str, *, timeout: float = 30.0) -> dict[str, Any]:
    try:
        async with asyncio.timeout(timeout):
            while True:
                payload = json.loads(await ws.recv())
                if payload.get("event") == event:
                    return payload
    except TimeoutError as exc:
        raise AssertionError(f"websocket event {event!r} was not received within {timeout}s") from exc


@asynccontextmanager
async def _e2e_ws(gateway: _E2EGateway, client_id: str) -> AsyncIterator[Any]:
    bootstrap = _e2e_bootstrap(gateway.layout)
    url = f"{bootstrap['ws_url']}?token={bootstrap['token']}&client_id={client_id}"
    async with websockets.connect(url) as ws:
        ready = await _recv_until(ws, "ready")
        assert ready["client_id"] == client_id
        yield ws


async def _new_e2e_chat(ws: Any, user_id: Any = _MISSING) -> str:
    envelope: dict[str, Any] = {"type": "new_chat"}
    if user_id is not _MISSING:
        envelope["user_id"] = user_id
    await ws.send(json.dumps(envelope))
    attached = await _recv_until(ws, "attached")
    chat_id = str(attached["chat_id"])
    await _recv_until(ws, "session_updated")
    await ws.send(
        json.dumps(
            {
                "type": "message",
                "chat_id": chat_id,
                "content": "/model",
                "webui": True,
                "turn_id": f"e2e-{chat_id}",
            }
        )
    )
    await _recv_until(ws, "turn_end")
    return chat_id


async def _fork_e2e_chat(ws: Any, source_chat_id: str) -> str:
    await ws.send(
        json.dumps(
            {
                "type": "fork_chat",
                "source_chat_id": source_chat_id,
                "before_user_index": 1,
                "title": "forked",
            }
        )
    )
    return str((await _recv_until(ws, "attached"))["chat_id"])


async def _delete_e2e_chat(ws: Any, key: str) -> dict[str, Any]:
    request_id = f"delete-{key.rsplit(':', 1)[-1]}"
    await ws.send(
        json.dumps(
            {
                "type": "webui_request",
                "request_id": request_id,
                "action": "session.delete",
                "payload": {"key": key},
            }
        )
    )
    return await _recv_until(ws, "webui_response")


@pytest.mark.asyncio
async def test_real_gateway_isolates_two_users_and_lists_everything_without_user_id(
    tmp_path: Path,
) -> None:
    gateway = _start_e2e_gateway(_e2e_layout(tmp_path))
    try:
        async with _e2e_ws(gateway, "iso-a") as ws_a, _e2e_ws(gateway, "iso-b") as ws_b:
            chat_a = await _new_e2e_chat(ws_a, "user-a")
            chat_legacy = await _new_e2e_chat(ws_a)
            chat_b = await _new_e2e_chat(ws_b, "user-b")
        key_a, key_legacy, key_b = (f"websocket:{chat}" for chat in (chat_a, chat_legacy, chat_b))

        assert gateway.keys("?user_id=user-a") == {key_a, key_legacy}
        assert gateway.keys("?user_id=user-b") == {key_b, key_legacy}
        assert gateway.keys() == {key_a, key_b, key_legacy}
        assert gateway.keys("?user_id=") == {key_a, key_b, key_legacy}
        assert gateway.keys("?user_id=user-b&limit=1") == {key_b, key_legacy}
        assert gateway.read_map() == {key_a: "user-a", key_b: "user-b"}
        assert gateway.map_path.parent == gateway.layout.data_dir / "webui"
        assert gateway.layout.home in gateway.map_path.parents
    finally:
        _stop_e2e_gateway(gateway.process)


@pytest.mark.asyncio
async def test_real_gateway_fork_inherits_source_owner_not_requester(tmp_path: Path) -> None:
    gateway = _start_e2e_gateway(_e2e_layout(tmp_path))
    try:
        async with _e2e_ws(gateway, "iso-a") as ws_a, _e2e_ws(gateway, "iso-b") as ws_b:
            owned_source = await _new_e2e_chat(ws_a, "user-a")
            legacy_source = await _new_e2e_chat(ws_a)
            owned_fork = await _fork_e2e_chat(ws_b, owned_source)
            legacy_fork = await _fork_e2e_chat(ws_a, legacy_source)
        source_key, owned_fork_key = f"websocket:{owned_source}", f"websocket:{owned_fork}"
        legacy_source_key, legacy_fork_key = (
            f"websocket:{legacy_source}",
            f"websocket:{legacy_fork}",
        )

        assert gateway.keys("?user_id=user-a") == {
            source_key,
            owned_fork_key,
            legacy_source_key,
            legacy_fork_key,
        }
        assert gateway.keys("?user_id=user-b") == {legacy_source_key, legacy_fork_key}
        assert gateway.read_map() == {source_key: "user-a", owned_fork_key: "user-a"}
        assert legacy_fork_key not in gateway.read_map()
    finally:
        _stop_e2e_gateway(gateway.process)


@pytest.mark.asyncio
async def test_real_gateway_delete_clears_mapping_and_keeps_webui_list_complete(
    tmp_path: Path,
) -> None:
    gateway = _start_e2e_gateway(_e2e_layout(tmp_path))
    try:
        async with _e2e_ws(gateway, "iso-a") as ws_a:
            doomed_chat = await _new_e2e_chat(ws_a, "user-a")
            kept_chat = await _new_e2e_chat(ws_a, "user-a")
            doomed_key, kept_key = f"websocket:{doomed_chat}", f"websocket:{kept_chat}"
            assert gateway.read_map() == {doomed_key: "user-a", kept_key: "user-a"}

            response = await _delete_e2e_chat(ws_a, doomed_key)

        assert response["ok"] is True, response
        assert response["result"] == {"deleted": True}
        assert gateway.read_map() == {kept_key: "user-a"}
        assert gateway.keys("?user_id=user-a") == {kept_key}
        assert gateway.keys("?user_id=user-b") == set()
        assert gateway.keys() == {kept_key}
    finally:
        _stop_e2e_gateway(gateway.process)


@pytest.mark.asyncio
async def test_real_gateway_temporary_chat_is_unlisted_and_unmapped(tmp_path: Path) -> None:
    gateway = _start_e2e_gateway(_e2e_layout(tmp_path))
    try:
        async with _e2e_ws(gateway, "iso-a") as ws_a:
            chat_a = await _new_e2e_chat(ws_a, "user-a")
            key_a = f"websocket:{chat_a}"
            await ws_a.send(json.dumps({"type": "new_temporary_chat", "user_id": "user-a"}))
            attached = await _recv_until(ws_a, "attached")
            assert attached["temporary"] is True
            temporary_key = f"websocket:{attached['chat_id']}"

        assert gateway.read_map() == {key_a: "user-a"}
        assert temporary_key not in gateway.read_map()
        assert gateway.keys("?user_id=user-a") == {key_a}
        assert gateway.keys("?user_id=user-b") == set()
        assert temporary_key not in gateway.keys()
    finally:
        _stop_e2e_gateway(gateway.process)


def test_real_gateway_startup_gc_keeps_archived_and_live_and_prunes_stale(
    tmp_path: Path,
) -> None:
    layout = _e2e_layout(tmp_path)
    sessions = SessionManager(layout.workspace, sessions_root=layout.data_dir / "sessions")
    live = sessions.get_or_create("websocket:e2e-live")
    live.add_message("user", "live")
    sessions.save(live)
    archived = sessions.get_or_create("websocket:e2e-archived")
    archived.add_message("user", "archived")
    sessions.save(archived)
    webui_dir = layout.data_dir / "webui"
    webui_dir.mkdir(parents=True, exist_ok=True)
    (webui_dir / "sidebar-state.json").write_text(
        json.dumps({"archived_keys": [archived.key]}),
        encoding="utf-8",
    )
    stale_key = "websocket:e2e-stale"
    user_sessions = get_instance(layout.data_dir)
    for key in (live.key, archived.key, stale_key):
        user_sessions.associate("user-a", key)

    gateway = _start_e2e_gateway(layout)
    try:
        assert gateway.read_map() == {live.key: "user-a", archived.key: "user-a"}
    finally:
        _stop_e2e_gateway(gateway.process)


def test_session_list_filter_has_a_single_wired_path() -> None:
    source = (_REPO_ROOT / "nanobot" / "webui" / "ws_http.py").read_text(encoding="utf-8")
    payload_start = source.index("def _sessions_list_payload(")
    payload_end = source.index("\n    def ", payload_start + 1)
    assert source.count("list_webui_sessions(") == 1, (
        "session list building must stay in _sessions_list_payload"
    )
    assert source.count("filter_sessions(") == 1, (
        "user filtering must have exactly one wired path (in _sessions_list_payload)"
    )
    assert "filter_sessions(" in source[payload_start:payload_end], (
        "filter_sessions must run inside _sessions_list_payload so both render branches filter"
    )
