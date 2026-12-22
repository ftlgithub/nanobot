"""Fork: user-to-session ownership map."""

from __future__ import annotations

import json
import logging
import os
import threading
import uuid
from collections.abc import Iterable
from contextlib import suppress
from pathlib import Path
from typing import Any, cast

from nanobot.config.home import get_home_path

logger = logging.getLogger(__name__)

MAP_FILENAME = "user_session_map.json"
WEBUI_DIRNAME = "webui"
FILE_MODE = 0o600


def _as_object(value: object) -> dict[str, object] | None:
    return cast(dict[str, object], value) if isinstance(value, dict) else None


def _parse_file(path: Path) -> dict[str, object]:
    payload = _as_object(json.loads(path.read_text(encoding="utf-8")))
    if payload is None:
        raise ValueError("expected a JSON object")
    return payload


def _filter_pairs(payload: dict[str, object], *, source: Path) -> dict[str, str]:
    pairs: dict[str, str] = {}
    skipped = 0
    for key, value in payload.items():
        if key and isinstance(value, str) and value:
            pairs[key] = value
        else:
            skipped += 1
    if skipped:
        logger.warning(
            "Ignoring %d invalid user session map entries in %s", skipped, source
        )
    return pairs


def _default_data_dir() -> Path:
    from nanobot.config.loader import get_config_path

    return get_config_path().parent


class UserSessionMap:
    """Thread-safe mapping from session key to owning user id."""

    def __init__(self, data_dir: str | Path) -> None:
        self._path = (
            Path(data_dir).expanduser().resolve(strict=False)
            / WEBUI_DIRNAME
            / MAP_FILENAME
        )
        self._lock = threading.Lock()
        self._map: dict[str, str] = {}
        self._load()

    def _load(self) -> None:
        if self._path.exists():
            try:
                payload = _parse_file(self._path)
            except (OSError, ValueError) as exc:
                logger.warning(
                    "Failed to load user session map %s: %s; starting with empty map",
                    self._path,
                    exc,
                )
                self._map = {}
                return
            self._map = _filter_pairs(payload, source=self._path)
            return
        legacy_path = get_home_path() / "workspace" / MAP_FILENAME
        if not legacy_path.exists():
            return
        try:
            legacy_payload = _parse_file(legacy_path)
        except (OSError, ValueError) as exc:
            logger.warning("Skipping legacy user session map %s: %s", legacy_path, exc)
            return
        self._map = _filter_pairs(legacy_payload, source=legacy_path)
        self._save_locked()

    def _save_locked(self) -> None:
        tmp: Path | None = None
        try:
            self._path.parent.mkdir(parents=True, exist_ok=True)
            tmp = self._path.with_name(f".{self._path.name}.{uuid.uuid4().hex}.tmp")
            fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, FILE_MODE)
            with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as handle:
                os.chmod(tmp, FILE_MODE)
                handle.write(
                    json.dumps(self._map, ensure_ascii=False, indent=2, sort_keys=True)
                )
                handle.flush()
                os.fsync(handle.fileno())
            os.replace(tmp, self._path)
            tmp = None
        except OSError as exc:
            logger.warning("Failed to persist user session map %s: %s", self._path, exc)
        finally:
            if tmp is not None:
                with suppress(OSError):
                    tmp.unlink(missing_ok=True)

    def associate(self, user_id: str, session_key: str) -> None:
        """Bind *session_key* to *user_id* and persist the mapping."""
        if not user_id or not session_key:
            return
        with self._lock:
            self._map[session_key] = user_id
            self._save_locked()

    def dissociate(self, session_key: str) -> None:
        """Remove the ownership mapping for *session_key*, if present."""
        if not session_key:
            return
        with self._lock:
            if session_key not in self._map:
                return
            del self._map[session_key]
            self._save_locked()

    def get_owner(self, session_key: str) -> str | None:
        """Return the user id owning *session_key*, or ``None`` for legacy sessions."""
        if not session_key:
            return None
        with self._lock:
            return self._map.get(session_key)

    def filter_sessions(
        self, sessions: list[dict[str, Any]], user_id: str
    ) -> list[dict[str, Any]]:
        """Keep legacy and *user_id*-owned sessions, hiding other users' sessions."""
        if not user_id or not sessions:
            return sessions
        with self._lock:
            owners = dict(self._map)
        visible: list[dict[str, Any]] = []
        for session in sessions:
            key = session.get("key")
            owner = owners.get(key) if isinstance(key, str) else None
            if owner is None or owner == user_id:
                visible.append(session)
        return visible

    def gc(self, valid_keys: Iterable[str]) -> None:
        """Remove mappings whose session keys are not in *valid_keys*."""
        valid = set(valid_keys)
        with self._lock:
            stale = [key for key in self._map if key not in valid]
            if not stale:
                return
            for key in stale:
                del self._map[key]
            self._save_locked()


_instances: dict[Path, UserSessionMap] = {}
_instances_lock = threading.Lock()


def get_instance(data_dir: str | Path | None = None) -> UserSessionMap:
    """Return the process-wide map for the resolved *data_dir*.

    When *data_dir* is omitted, the current instance's config directory is used.
    """
    base = Path(data_dir).expanduser() if data_dir is not None else _default_data_dir()
    resolved = base.resolve(strict=False)
    with _instances_lock:
        instance = _instances.get(resolved)
        if instance is None:
            instance = UserSessionMap(resolved)
            _instances[resolved] = instance
        return instance


__all__ = ["UserSessionMap", "get_instance"]
