from __future__ import annotations

from typing import Any, cast
from uuid import uuid4

from loguru import logger


def ensure_nav_id(nav_data: dict[str, Any]) -> dict[str, Any]:
    """Return navigation data with a stable correlation id.

    The id is additive: existing navigation fields and terminal events are
    untouched, so older clients keep working.
    """
    existing = nav_data.get("nav_id")
    if isinstance(existing, str) and existing:
        return nav_data
    return {**nav_data, "nav_id": uuid4().hex}


async def handle_nav_ack(
    router: Any,
    connection: Any,
    envelope: dict[str, Any],
) -> bool:
    """Handle a ``navigation_ack`` frame from the extension.

    Returns ``True`` when the envelope was an ack (including malformed acks),
    so the command router stops dispatching it as a normal command.
    """
    command_type = envelope.get("type")
    if command_type not in {"navigation_ack", "nav_ack"}:
        return False

    raw_payload = envelope.get("payload")
    payload: dict[str, Any] = (
        cast(dict[str, Any], raw_payload) if isinstance(raw_payload, dict) else envelope
    )

    nav_id: object = payload.get("nav_id") or payload.get("id")
    chat_id: object = payload.get("chat_id") or envelope.get("chat_id")
    status: object = payload.get("status")
    route: object = payload.get("route")
    detail: object = payload.get("detail") or payload.get("reason")

    if not isinstance(nav_id, str) or not nav_id:
        logger.warning("Invalid navigation ack: missing nav_id | raw={!r}", envelope)
        return True
    if not isinstance(chat_id, str) or not chat_id:
        logger.warning("Invalid navigation ack: missing chat_id | nav_id={} raw={!r}", nav_id, envelope)
        return True
    if status not in {"ok", "failed"}:
        logger.warning("Invalid navigation ack: bad status={!r} | nav_id={} raw={!r}", status, nav_id, envelope)
        return True

    logger.info(
        "Navigation ack nav_id={} chat_id={} status={} route={} detail={}",
        nav_id,
        chat_id,
        status,
        route,
        detail,
    )
    if status != "failed":
        return True

    reason = detail if isinstance(detail, str) and detail else route if isinstance(route, str) and route else nav_id
    text = f"导航失败：{reason}"
    transport = getattr(router, "_transport", None)
    if transport is None:
        return True
    for subscriber in transport.webui_subscribers(chat_id):
        await transport.webui_send_event(
            subscriber,
            "message",
            chat_id=chat_id,
            text=text,
            turn_id=f"nav-ack-{nav_id}",
            turn_phase="answer",
            turn_seq=0,
            response_input_ids=[],
        )
    return True
