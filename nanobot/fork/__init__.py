"""Fork patch layer: centralized home for fork-specific modifications.

All fork-local behavior lives under this package so that upstream rebases
never touch fork logic. Upstream files keep only thin call points annotated
with ``# FORK-HOOK`` comments (see ``docs/fork-integration.md``).
"""

from __future__ import annotations

from nanobot.fork.llm_error import mask_llm_error
from nanobot.fork.navigation import parse_nav_marker

__all__ = ["mask_llm_error", "parse_nav_marker"]
