"""Fork: NAV marker parsing and navigation dispatch helpers."""

from __future__ import annotations

import json
import logging
import re
from contextvars import ContextVar, Token
from dataclasses import dataclass
from typing import Any, cast
from urllib.parse import urlsplit

logger = logging.getLogger(__name__)

_NAV_MARKER_RE = re.compile(r"<!--NAV:(.*?)-->")
_NAV_ROUTE_ACTIONS = {"navigate", "replace"}
_DENIAL_RE = re.compile(
    r"("
    r"没有找到|未找到|找不到|不存在|未收录|暂无|无法找到"
    r"|路由表(里|中)?没有"
    r"|没有[^。\n]{0,12}(页面|模块|路由|入口)"
    r")"
)
_CONFIRM_RE = re.compile(r"(已跳转|已导航|跳转到|导航到)")


def _nav_denied_by_text(text: str) -> bool:
    """Whether the answer denies the requested route without confirming another one."""
    return bool(_DENIAL_RE.search(text)) and not bool(_CONFIRM_RE.search(text))


def _extract_marker(text: str) -> tuple[Any | None, str]:
    """Lenient marker extraction used by the legacy ``parse_nav_marker`` API."""
    match = _NAV_MARKER_RE.search(text)
    if not match:
        return None, text
    try:
        nav_data = json.loads(match.group(1))
    except json.JSONDecodeError:
        return None, text
    cleaned = (text[: match.start()] + text[match.end() :]).strip()
    return nav_data, cleaned


def parse_nav_marker(text: str) -> tuple[dict[str, Any] | None, str]:
    """Extract a ``<!--NAV:{json}-->`` marker from *text*.

    Returns ``(nav_dict, cleaned_text)`` where *cleaned_text* has the marker
    stripped. When no marker is present, or the embedded JSON is malformed,
    returns ``(None, text)`` unchanged (malformed markers are left in place,
    matching the original inline behavior).

    This function stays lenient for backward compatibility. Use
    :func:`extract_nav_marker` when navigation-specific validation is needed.
    """
    nav_data, cleaned = _extract_marker(text)
    return nav_data, cleaned  # type: ignore[return-value]


def _nav_route(nav_data: dict[str, Any]) -> str | None:
    payload = nav_data.get("payload")
    if isinstance(payload, dict):
        payload = cast(dict[str, Any], payload)
        for key in ("route", "fullUrl"):
            value = payload.get(key)
            if isinstance(value, str) and value:
                return value
    for key in ("route", "url", "path"):
        value = nav_data.get(key)
        if isinstance(value, str) and value:
            return value
    return None


def _is_buz_route(route: str) -> bool:
    if route.startswith("/buz/"):
        return True
    if "://" in route:
        return urlsplit(route).path.startswith("/buz/")
    return False


def extract_nav_marker(text: str) -> tuple[dict[str, Any] | None, str, str | None]:
    """Extract and validate a NAV marker.

    Returns ``(nav, cleaned, error)``. On validation failure the marker is left
    in *cleaned* so it remains visible, and *error* explains why it was not
    dispatched. ``action`` is required unless a shorthand route is present.
    """
    match = _NAV_MARKER_RE.search(text)
    if not match:
        return None, text, None
    try:
        nav_data = json.loads(match.group(1))
    except json.JSONDecodeError as exc:
        return None, text, f"invalid NAV JSON: {exc.msg}"
    if not isinstance(nav_data, dict):
        return None, text, "NAV payload must be a JSON object"
    nav_data = cast(dict[str, Any], nav_data)

    action = nav_data.get("action")
    route = _nav_route(nav_data)
    if action is None:
        if route is None:
            return None, text, "NAV payload is missing a string 'action'"
        action = "navigate"
    if not isinstance(action, str) or not action:
        return None, text, "NAV payload is missing a string 'action'"
    if action in _NAV_ROUTE_ACTIONS:
        if route is None:
            return None, text, "NAV navigate action requires a route"
        if not _is_buz_route(route):
            return None, text, "NAV navigate route must start with /buz/"

    cleaned = (text[: match.start()] + text[match.end() :]).strip()
    return nav_data, cleaned, None


@dataclass
class NavCollector:
    """Per-turn NAV collector; last valid marker wins."""

    nav: dict[str, Any] | None = None
    error: str | None = None
    source: str | None = None

    def record(self, text: str, *, source: str) -> str:
        nav, cleaned, error = extract_nav_marker(text)
        if nav is not None and _nav_denied_by_text(cleaned):
            logger.warning(
                "Suppressing NAV: answer denies the route | source=%s | text=%r",
                source,
                cleaned[:160],
            )
            self.nav = None
            self.source = None
            self.error = None
        elif nav is not None:
            self.nav = nav
            self.source = source
            self.error = None
        elif error is not None:
            self.error = error
            logger.warning("Invalid NAV marker from %s: %s | raw=%r", source, error, text)
        return cleaned

    def consume(self) -> dict[str, Any] | None:
        nav = self.nav
        self.nav = None
        return nav


_nav_collector: ContextVar[NavCollector | None] = ContextVar(
    "nanobot_fork_nav_collector", default=None,
)


def bind_nav_collector(collector: NavCollector) -> Token[NavCollector | None]:
    return _nav_collector.set(collector)


def reset_nav_collector(token: Token[NavCollector | None]) -> None:
    _nav_collector.reset(token)


def current_nav_collector() -> NavCollector | None:
    return _nav_collector.get()


def record_nav(text: str, *, source: str) -> str:
    collector = _nav_collector.get()
    if collector is None:
        return text
    return collector.record(text, source=source)


def record_nav_from_tool(text: str) -> str:
    return record_nav(text, source="message_tool")


def consume_nav() -> dict[str, Any] | None:
    collector = _nav_collector.get()
    return collector.consume() if collector is not None else None


def consume_nav_error() -> str | None:
    collector = _nav_collector.get()
    if collector is None:
        return None
    error = collector.error
    collector.error = None
    return error


def resolve_nav_for_outbound(final_content: str) -> tuple[dict[str, Any] | None, str]:
    """Resolve the turn's NAV at the single outbound exit.

    Collector result wins over a marker in the final content only when the
    final content has no valid marker; a valid final marker is last-wins.
    """
    collector = _nav_collector.get()
    nav = collector.consume() if collector is not None else None
    parsed_nav, cleaned, error = extract_nav_marker(final_content)
    if parsed_nav is not None:
        if _nav_denied_by_text(cleaned):
            logger.warning(
                "Suppressing NAV: final answer denies the route | text=%r",
                cleaned[:160],
            )
            return None, cleaned
        return parsed_nav, cleaned
    if error is not None and collector is not None:
        collector.error = error
        logger.warning("Invalid NAV marker in final content: %s | raw=%r", error, final_content)
    if nav is not None and _nav_denied_by_text(final_content):
        logger.warning(
            "Suppressing NAV: final answer denies the route | text=%r",
            final_content[:160],
        )
        return None, final_content
    return nav, final_content
