"""Tests for the fork user-to-session ownership map."""

from __future__ import annotations

import json
import logging
import os
import stat
import threading
import time
from collections.abc import Iterator
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import pytest

from nanobot.config.home import get_selected_home_path, set_home_path
from nanobot.fork.user_session import UserSessionMap, get_instance

MAP_RELATIVE_PATH = Path("webui") / "user_session_map.json"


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


def _map_path(data_dir: Path) -> Path:
    return data_dir / MAP_RELATIVE_PATH


def _read_map(path: Path) -> dict[str, object]:
    payload = json.loads(path.read_text(encoding="utf-8"))
    assert isinstance(payload, dict)
    return payload


def test_associate_persists_mapping_as_json_with_0600_permissions(tmp_path: Path) -> None:
    data_dir = tmp_path / "instance"
    user_map = get_instance(data_dir)

    user_map.associate("user-a", "websocket:s1")

    assert user_map.get_owner("websocket:s1") == "user-a"
    map_path = _map_path(data_dir)
    assert _read_map(map_path) == {"websocket:s1": "user-a"}
    assert stat.S_IMODE(map_path.stat().st_mode) == 0o600


def test_associate_ignores_empty_user_id_or_session_key(tmp_path: Path) -> None:
    data_dir = tmp_path / "instance"
    user_map = get_instance(data_dir)

    user_map.associate("", "websocket:s1")
    user_map.associate("user-a", "")

    assert user_map.get_owner("websocket:s1") is None
    assert user_map.get_owner("") is None
    assert not _map_path(data_dir).exists()


def test_reassociate_overwrites_owner(tmp_path: Path) -> None:
    data_dir = tmp_path / "instance"
    user_map = get_instance(data_dir)

    user_map.associate("user-a", "websocket:s1")
    user_map.associate("user-b", "websocket:s1")

    assert user_map.get_owner("websocket:s1") == "user-b"
    assert _read_map(_map_path(data_dir)) == {"websocket:s1": "user-b"}


def test_dissociate_removes_mapping_and_missing_key_is_noop(tmp_path: Path) -> None:
    data_dir = tmp_path / "instance"
    user_map = get_instance(data_dir)
    user_map.associate("user-a", "websocket:s1")
    user_map.associate("user-a", "websocket:s2")
    map_path = _map_path(data_dir)

    user_map.dissociate("websocket:s1")

    assert user_map.get_owner("websocket:s1") is None
    assert user_map.get_owner("websocket:s2") == "user-a"
    assert _read_map(map_path) == {"websocket:s2": "user-a"}

    before = map_path.stat()
    user_map.dissociate("websocket:missing")
    user_map.dissociate("")
    after = map_path.stat()

    assert after.st_mtime_ns == before.st_mtime_ns
    assert _read_map(map_path) == {"websocket:s2": "user-a"}


def test_filter_sessions_keeps_legacy_and_own_sessions_and_hides_others(tmp_path: Path) -> None:
    data_dir = tmp_path / "instance"
    user_map = get_instance(data_dir)
    user_map.associate("user-a", "websocket:s1")
    user_map.associate("user-b", "websocket:s2")
    user_map.associate("user-a", "websocket:s4")
    sessions = [
        {"key": "websocket:s1", "title": "a"},
        {"key": "websocket:s2", "title": "b"},
        {"key": "websocket:s3", "title": "legacy"},
        {"key": "websocket:s4", "title": "a2"},
    ]

    assert user_map.filter_sessions(sessions, "user-a") == [
        {"key": "websocket:s1", "title": "a"},
        {"key": "websocket:s3", "title": "legacy"},
        {"key": "websocket:s4", "title": "a2"},
    ]
    assert user_map.filter_sessions(sessions, "user-b") == [
        {"key": "websocket:s2", "title": "b"},
        {"key": "websocket:s3", "title": "legacy"},
    ]
    assert user_map.filter_sessions(sessions, "user-c") == [
        {"key": "websocket:s3", "title": "legacy"},
    ]


def test_filter_sessions_returns_input_when_user_id_or_sessions_empty(tmp_path: Path) -> None:
    user_map = get_instance(tmp_path / "instance")
    sessions = [{"key": "websocket:s1"}]

    assert user_map.filter_sessions(sessions, "") == sessions
    assert user_map.filter_sessions([], "user-a") == []


def test_get_instance_caches_resolved_data_dir_and_isolates_instances(tmp_path: Path) -> None:
    data_dir = tmp_path / "instance"
    same = get_instance(str(data_dir / "sub" / ".."))

    assert get_instance(data_dir) is same

    other = get_instance(tmp_path / "other")
    assert other is not same

    same.associate("user-a", "websocket:s1")
    other.associate("user-b", "websocket:s2")

    assert other.get_owner("websocket:s1") is None
    assert same.get_owner("websocket:s2") is None
    assert _read_map(_map_path(data_dir)) == {"websocket:s1": "user-a"}
    assert _read_map(_map_path(tmp_path / "other")) == {"websocket:s2": "user-b"}


def test_writes_replace_atomically_without_temp_leftovers(tmp_path: Path) -> None:
    data_dir = tmp_path / "instance"
    user_map = get_instance(data_dir)
    user_map.associate("user-a", "websocket:seed")
    map_path = _map_path(data_dir)

    before = map_path.stat()
    user_map.associate("user-a", "websocket:next")
    after = map_path.stat()

    assert _read_map(map_path) == {
        "websocket:seed": "user-a",
        "websocket:next": "user-a",
    }
    if os.name != "nt":
        assert after.st_ino != before.st_ino
    assert [entry.name for entry in map_path.parent.iterdir()] == [
        "user_session_map.json"
    ]


def test_concurrent_associate_and_dissociate_keep_file_valid_and_consistent(
    tmp_path: Path,
) -> None:
    data_dir = tmp_path / "instance"
    user_map = get_instance(data_dir)
    user_map.associate("user-seed", "websocket:seed")
    map_path = _map_path(data_dir)
    stop = threading.Event()
    read_errors: list[BaseException] = []

    def read_loop() -> None:
        while not stop.is_set():
            try:
                payload = json.loads(map_path.read_text(encoding="utf-8"))
                if not isinstance(payload, dict):
                    raise AssertionError("map file must contain a JSON object")
            except BaseException as exc:
                read_errors.append(exc)
                return

    reader = threading.Thread(target=read_loop, daemon=True)
    reader.start()
    try:
        keys = [f"websocket:{index}" for index in range(24)]
        with ThreadPoolExecutor(max_workers=8) as pool:
            list(
                pool.map(
                    lambda key: user_map.associate(f"user-a-{key}", key), keys
                )
            )
        expected = {"websocket:seed": "user-seed"}
        expected.update({key: f"user-a-{key}" for key in keys})
        assert _read_map(map_path) == expected

        def mutate(index: int) -> None:
            key = keys[index]
            if index % 2 == 0:
                user_map.dissociate(key)
            else:
                user_map.associate("user-b", key)

        with ThreadPoolExecutor(max_workers=8) as pool:
            list(pool.map(mutate, range(len(keys))))

        expected = {
            "websocket:seed": "user-seed",
            **{keys[index]: "user-b" for index in range(len(keys)) if index % 2},
        }
        assert _read_map(map_path) == expected
        for key in keys:
            assert user_map.get_owner(key) == expected.get(key)
    finally:
        stop.set()
        reader.join(timeout=5)

    assert not read_errors
    assert [entry.name for entry in map_path.parent.iterdir()] == [
        "user_session_map.json"
    ]


def test_write_failure_warns_keeps_in_memory_map_and_recovers(
    tmp_path: Path, caplog: pytest.LogCaptureFixture
) -> None:
    data_dir = tmp_path / "instance"
    data_dir.mkdir()
    blocker = data_dir / "webui"
    blocker.write_text("not a directory", encoding="utf-8")
    user_map = get_instance(data_dir)

    with caplog.at_level(logging.WARNING):
        user_map.associate("user-a", "websocket:s1")

    assert user_map.get_owner("websocket:s1") == "user-a"
    assert any(
        "Failed to persist" in record.getMessage() for record in caplog.records
    )

    blocker.unlink()
    user_map.associate("user-b", "websocket:s2")

    assert _read_map(_map_path(data_dir)) == {
        "websocket:s1": "user-a",
        "websocket:s2": "user-b",
    }


def test_first_load_imports_valid_legacy_entries_and_preserves_legacy(
    tmp_path: Path, isolated_home: Path
) -> None:
    legacy = isolated_home / "workspace" / "user_session_map.json"
    legacy.write_text(
        json.dumps(
            {
                "websocket:s1": "user-a",
                "websocket:empty": "",
                "websocket:number": 7,
                "": "user-empty",
                "websocket:s2": "user-b",
            }
        ),
        encoding="utf-8",
    )
    legacy_before = legacy.read_bytes()
    data_dir = tmp_path / "instance"

    user_map = get_instance(data_dir)

    assert user_map.get_owner("websocket:s1") == "user-a"
    assert user_map.get_owner("websocket:s2") == "user-b"
    assert user_map.get_owner("websocket:empty") is None
    assert user_map.get_owner("websocket:number") is None
    assert user_map.get_owner("") is None
    map_path = _map_path(data_dir)
    assert _read_map(map_path) == {
        "websocket:s1": "user-a",
        "websocket:s2": "user-b",
    }
    assert stat.S_IMODE(map_path.stat().st_mode) == 0o600
    assert legacy.read_bytes() == legacy_before


def test_existing_new_map_is_not_reimported_from_legacy(
    tmp_path: Path, isolated_home: Path
) -> None:
    legacy = isolated_home / "workspace" / "user_session_map.json"
    legacy.write_text(
        json.dumps({"websocket:s1": "user-a", "websocket:s2": "user-b"}),
        encoding="utf-8",
    )
    data_dir = tmp_path / "instance"
    first = get_instance(data_dir)
    first.dissociate("websocket:s1")
    assert _read_map(_map_path(data_dir)) == {"websocket:s2": "user-b"}

    second = UserSessionMap(data_dir)

    assert second.get_owner("websocket:s1") is None
    assert second.get_owner("websocket:s2") == "user-b"
    assert _read_map(_map_path(data_dir)) == {"websocket:s2": "user-b"}


def test_missing_legacy_starts_with_empty_map(tmp_path: Path) -> None:
    data_dir = tmp_path / "instance"

    user_map = get_instance(data_dir)

    assert user_map.get_owner("websocket:s1") is None
    assert not _map_path(data_dir).exists()


@pytest.mark.parametrize("content", ["{not-json", '["websocket:s1"]'])
def test_corrupt_or_non_object_legacy_is_skipped_with_warning(
    tmp_path: Path,
    isolated_home: Path,
    caplog: pytest.LogCaptureFixture,
    content: str,
) -> None:
    legacy = isolated_home / "workspace" / "user_session_map.json"
    legacy.write_text(content, encoding="utf-8")
    legacy_before = legacy.read_bytes()
    data_dir = tmp_path / "instance"

    with caplog.at_level(logging.WARNING):
        user_map = get_instance(data_dir)

    assert user_map.get_owner("websocket:s1") is None
    assert not _map_path(data_dir).exists()
    assert legacy.read_bytes() == legacy_before
    assert any("legacy" in record.getMessage().lower() for record in caplog.records)


def test_legacy_workspace_and_new_webui_paths_are_independent_under_same_home(
    isolated_home: Path,
) -> None:
    legacy = isolated_home / "workspace" / "user_session_map.json"
    legacy.write_text(
        json.dumps({"websocket:s1": "user-a"}), encoding="utf-8"
    )
    legacy_before = legacy.read_bytes()

    user_map = get_instance(isolated_home)

    map_path = _map_path(isolated_home)
    assert user_map.get_owner("websocket:s1") == "user-a"
    assert _read_map(map_path) == {"websocket:s1": "user-a"}
    assert legacy.read_bytes() == legacy_before


@pytest.mark.parametrize(
    "content", ["{broken", '["websocket:s1"]', '{"websocket:s1": 5}']
)
def test_corrupt_new_map_loads_empty_warns_without_overwriting_and_recovers(
    tmp_path: Path,
    caplog: pytest.LogCaptureFixture,
    content: str,
) -> None:
    data_dir = tmp_path / "instance"
    map_path = _map_path(data_dir)
    map_path.parent.mkdir(parents=True)
    map_path.write_text(content, encoding="utf-8")
    corrupt_before = map_path.read_bytes()

    with caplog.at_level(logging.WARNING):
        user_map = get_instance(data_dir)

    assert user_map.get_owner("websocket:s1") is None
    assert map_path.read_bytes() == corrupt_before
    assert any(
        str(map_path) in record.getMessage() for record in caplog.records
    )

    user_map.associate("user-a", "websocket:s1")

    assert _read_map(map_path) == {"websocket:s1": "user-a"}
    assert stat.S_IMODE(map_path.stat().st_mode) == 0o600


def test_gc_removes_stale_keys_persists_and_skips_clean_rewrite(
    tmp_path: Path,
) -> None:
    data_dir = tmp_path / "instance"
    user_map = get_instance(data_dir)
    user_map.associate("user-a", "websocket:s1")
    user_map.associate("user-b", "websocket:s2")
    user_map.associate("user-c", "websocket:s3")
    map_path = _map_path(data_dir)

    user_map.gc({"websocket:s1", "websocket:s3"})

    expected = {"websocket:s1": "user-a", "websocket:s3": "user-c"}
    assert _read_map(map_path) == expected
    assert user_map.get_owner("websocket:s2") is None
    reloaded = UserSessionMap(data_dir)
    assert reloaded.get_owner("websocket:s1") == "user-a"
    assert reloaded.get_owner("websocket:s2") is None
    assert [entry.name for entry in map_path.parent.iterdir()] == [
        "user_session_map.json"
    ]

    before = map_path.stat()
    time.sleep(0.01)
    user_map.gc({"websocket:s1", "websocket:s3", "websocket:unrelated"})
    after = map_path.stat()

    assert after.st_mtime_ns == before.st_mtime_ns
    assert _read_map(map_path) == expected

    user_map.gc(set())

    assert _read_map(map_path) == {}
    assert user_map.get_owner("websocket:s1") is None
    assert user_map.get_owner("websocket:s3") is None
