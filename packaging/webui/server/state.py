"""Server-side page state for the installer WebUI.

The frontend is a renderer: a refresh re-reads this snapshot instead of
replaying browser memory. The install/uninstall screens extend the same
record in later tickets.
"""

import threading


class PageState:
    """Thread-safe snapshot of the wizard's server-held state."""

    def __init__(self):
        self._lock = threading.Lock()
        self._mode = "install"
        self._screen = "detect"
        self._form = {}
        self._detect = {"items": [], "components": []}
        self._validation = {}

    def snapshot(self):
        with self._lock:
            return {
                "mode": self._mode,
                "screen": self._screen,
                "form": dict(self._form),
                "detect": {
                    "items": list(self._detect["items"]),
                    "components": list(self._detect["components"]),
                },
                "validation": {field: dict(result) for field, result in self._validation.items()},
            }

    def update_form(self, fields):
        with self._lock:
            self._form.update(fields)

    def record_detect(self, items, components):
        with self._lock:
            self._detect = {"items": list(items), "components": list(components)}

    def record_validation(self, fields):
        with self._lock:
            self._validation = {
                event["field"]: {"ok": event["ok"], "reason": event["reason"]}
                for event in fields
            }
