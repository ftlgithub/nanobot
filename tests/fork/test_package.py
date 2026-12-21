"""Tests for the nanobot.fork package skeleton and public exports."""

from __future__ import annotations

import importlib

import nanobot.fork
from nanobot.fork.llm_error import MASKED_ERROR_MESSAGE
from nanobot.fork.llm_error import mask_llm_error as llm_error_mask_llm_error
from nanobot.fork.navigation import parse_nav_marker as navigation_parse_nav_marker


def test_package_reexports_navigation_and_llm_error_entry_points() -> None:
    assert nanobot.fork.parse_nav_marker is navigation_parse_nav_marker
    assert nanobot.fork.mask_llm_error is llm_error_mask_llm_error
    assert "parse_nav_marker" in nanobot.fork.__all__
    assert "mask_llm_error" in nanobot.fork.__all__


def test_package_exports_are_usable() -> None:
    nav, cleaned = nanobot.fork.parse_nav_marker('hi <!--NAV:{"route":"/buz/report"}--> there')
    assert nav == {"route": "/buz/report"}
    assert cleaned == "hi  there"
    assert nanobot.fork.mask_llm_error("Error: boom") == MASKED_ERROR_MESSAGE


def test_fork_package_modules_are_importable() -> None:
    for module_name in (
        "nanobot.fork.navigation",
        "nanobot.fork.llm_error",
        "nanobot.fork.cors",
        "nanobot.fork.user_session",
    ):
        assert importlib.import_module(module_name) is not None
