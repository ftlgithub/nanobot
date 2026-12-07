"""Tests for fork NAV marker parsing."""

from __future__ import annotations

from nanobot.fork.navigation import (
    NavCollector,
    bind_nav_collector,
    consume_nav_error,
    extract_nav_marker,
    parse_nav_marker,
    record_nav,
    reset_nav_collector,
    resolve_nav_for_outbound,
)


def test_no_marker_returns_original_text() -> None:
    text = "hello world"
    nav, cleaned = parse_nav_marker(text)
    assert nav is None
    assert cleaned == text


def test_valid_marker_extracts_dict_and_strips_marker() -> None:
    text = 'prefix <!--NAV:{"page": "settings"}--> suffix'
    nav, cleaned = parse_nav_marker(text)
    assert nav == {"page": "settings"}
    # strip() only trims leading/trailing whitespace; interior spacing is kept
    assert cleaned == "prefix  suffix"


def test_marker_strip_removes_marker_only() -> None:
    text = 'before <!--NAV:{"x": 1}--> after'
    _, cleaned = parse_nav_marker(text)
    assert "<!--NAV" not in cleaned
    assert cleaned == "before  after"


def test_malformed_json_leaves_text_unchanged() -> None:
    text = "keep <!--NAV:not-json--> intact"
    nav, cleaned = parse_nav_marker(text)
    assert nav is None
    assert cleaned == text


def test_non_dict_json_is_returned_as_is() -> None:
    text = '<!--NAV:[1, 2, 3]--> rest'
    nav, cleaned = parse_nav_marker(text)
    assert nav == [1, 2, 3]
    assert cleaned == "rest"


def test_marker_at_start_cleans_leading_space() -> None:
    text = '<!--NAV:{"a": 1}-->body'
    nav, cleaned = parse_nav_marker(text)
    assert nav == {"a": 1}
    assert cleaned == "body"


def test_marker_requires_colon_prefix() -> None:
    text = "plain comment <!--NAV without json-->"
    nav, cleaned = parse_nav_marker(text)
    assert nav is None
    assert cleaned == text


def test_extract_valid_navigate_marker() -> None:
    text = 'go <!--NAV:{"action":"navigate","payload":{"route":"/buz/report"}}--> now'
    nav, cleaned, error = extract_nav_marker(text)
    assert error is None
    assert nav == {"action": "navigate", "payload": {"route": "/buz/report"}}
    assert cleaned == "go  now"


def test_extract_shorthand_route_is_valid() -> None:
    text = '<!--NAV:{"route":"/buz/alertmgt/list"}-->'
    nav, cleaned, error = extract_nav_marker(text)
    assert error is None
    assert nav == {"route": "/buz/alertmgt/list"}
    assert cleaned == ""


def test_extract_invalid_json_keeps_marker_and_reports_error() -> None:
    text = "keep <!--NAV:not-json--> intact"
    nav, cleaned, error = extract_nav_marker(text)
    assert nav is None
    assert cleaned == text
    assert error is not None
    assert "invalid NAV JSON" in error


def test_extract_missing_action_keeps_marker_and_reports_error() -> None:
    text = '<!--NAV:{"foo":"bar"}-->'
    nav, cleaned, error = extract_nav_marker(text)
    assert nav is None
    assert cleaned == text
    assert error is not None
    assert "action" in error


def test_extract_non_buz_route_keeps_marker_and_reports_error() -> None:
    text = '<!--NAV:{"action":"navigate","payload":{"route":"/other"}}-->'
    nav, cleaned, error = extract_nav_marker(text)
    assert nav is None
    assert cleaned == text
    assert error is not None
    assert "/buz/" in error


def test_collector_last_valid_marker_wins_and_strips() -> None:
    collector = NavCollector()
    first = collector.record('a <!--NAV:{"route":"/buz/one"}--> b', source="tool")
    second = collector.record('c <!--NAV:{"route":"/buz/two"}--> d', source="final")
    assert first == "a  b"
    assert second == "c  d"
    assert collector.nav == {"route": "/buz/two"}
    assert collector.source == "final"
    assert collector.error is None


def test_collector_invalid_marker_does_not_override_valid() -> None:
    collector = NavCollector()
    collector.record('<!--NAV:{"route":"/buz/one"}-->', source="tool")
    cleaned = collector.record("<!--NAV:not-json-->", source="final")
    assert cleaned == "<!--NAV:not-json-->"
    assert collector.nav == {"route": "/buz/one"}
    assert collector.error is not None


def test_resolve_nav_prefers_final_marker() -> None:
    collector = NavCollector()
    token = bind_nav_collector(collector)
    try:
        record_nav('<!--NAV:{"route":"/buz/tool"}-->', source="tool")
        nav, cleaned = resolve_nav_for_outbound(
            'answer <!--NAV:{"route":"/buz/final"}-->',
        )
    finally:
        reset_nav_collector(token)
    assert nav == {"route": "/buz/final"}
    assert cleaned == "answer"


def test_resolve_nav_falls_back_to_collector() -> None:
    collector = NavCollector()
    token = bind_nav_collector(collector)
    try:
        record_nav('<!--NAV:{"route":"/buz/tool"}-->', source="tool")
        nav, cleaned = resolve_nav_for_outbound("plain answer")
    finally:
        reset_nav_collector(token)
    assert nav == {"route": "/buz/tool"}
    assert cleaned == "plain answer"


def test_record_nav_without_collector_is_noop() -> None:
    text = '<!--NAV:{"route":"/buz/one"}-->'
    assert record_nav(text, source="tool") == text


def test_resolve_invalid_nav_records_visible_error() -> None:
    collector = NavCollector()
    token = bind_nav_collector(collector)
    try:
        nav, cleaned = resolve_nav_for_outbound('<!--NAV:{"foo":"bar"}-->')
        error = consume_nav_error()
        assert consume_nav_error() is None
    finally:
        reset_nav_collector(token)
    assert nav is None
    assert cleaned == '<!--NAV:{"foo":"bar"}-->'
    assert error is not None
    assert "action" in error


def test_collector_suppresses_nav_when_answer_denies_route() -> None:
    collector = NavCollector()
    cleaned = collector.record(
        '没有找到"食堂管理"页面 <!--NAV:{"route":"/buz/dashboard"}-->',
        source="final",
    )
    assert cleaned == '没有找到"食堂管理"页面'
    assert collector.nav is None
    assert collector.error is None


def test_collector_clears_previous_nav_when_final_answer_denies_route() -> None:
    collector = NavCollector()
    collector.record('<!--NAV:{"route":"/buz/one"}-->', source="tool")
    collector.record(
        '没有找到"审计报告"页面 <!--NAV:{"route":"/buz/report"}-->',
        source="final",
    )
    assert collector.nav is None
    assert collector.source is None


def test_resolve_suppresses_final_nav_when_answer_denies_route() -> None:
    collector = NavCollector()
    token = bind_nav_collector(collector)
    try:
        nav, cleaned = resolve_nav_for_outbound(
            '没有找到"食堂管理"页面 <!--NAV:{"route":"/buz/dashboard"}-->',
        )
    finally:
        reset_nav_collector(token)
    assert nav is None
    assert cleaned == '没有找到"食堂管理"页面'


def test_resolve_suppresses_collector_nav_when_final_text_denies_route() -> None:
    collector = NavCollector()
    token = bind_nav_collector(collector)
    try:
        record_nav('<!--NAV:{"route":"/buz/report"}-->', source="tool")
        nav, cleaned = resolve_nav_for_outbound('没有找到"审计报告"页面')
    finally:
        reset_nav_collector(token)
    assert nav is None
    assert cleaned == '没有找到"审计报告"页面'


def test_resolve_suppresses_nav_when_answer_says_route_table_has_no_page() -> None:
    collector = NavCollector()
    token = bind_nav_collector(collector)
    try:
        nav, cleaned = resolve_nav_for_outbound(
            '路由表里没有"审计报告"页面，最接近的是报表模块 '
            '<!--NAV:{"route":"/buz/report"}-->',
        )
    finally:
        reset_nav_collector(token)
    assert nav is None
    assert "路由表里没有" in cleaned


def test_resolve_keeps_nav_when_denial_then_confirms_another_route() -> None:
    collector = NavCollector()
    token = bind_nav_collector(collector)
    try:
        nav, cleaned = resolve_nav_for_outbound(
            '没有找到旧页面，已跳转到 <!--NAV:{"route":"/buz/dashboard"}-->',
        )
    finally:
        reset_nav_collector(token)
    assert nav == {"route": "/buz/dashboard"}
    assert cleaned == "没有找到旧页面，已跳转到"
