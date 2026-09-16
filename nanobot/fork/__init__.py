"""Fork patch layer: centralized home for fork-specific modifications.

All fork-local behavior lives under this package so that upstream rebases
never touch fork logic. Upstream files keep only thin call points annotated
with ``# FORK-HOOK`` comments (see ``docs/fork-integration.md``).
"""

from __future__ import annotations


__all__: list[str] = []
