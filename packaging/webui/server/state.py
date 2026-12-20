"""Server-side page state for the installer WebUI.

The frontend is a renderer: a refresh re-reads this snapshot instead of
replaying browser memory. Install and uninstall keep their own detect result
and form draft in the same record, and a mode switch resets both drafts.
"""

import threading

UNINSTALL_COMPONENTS = ("gateway", "tts", "stt", "asr")
UNINSTALL_DEFAULT_FORM = {"components": "", "purge": False, "purge_data": False, "data_confirm": False}


def _installed_components(components):
    return [
        entry["id"]
        for entry in components
        if entry.get("id") in UNINSTALL_COMPONENTS and entry.get("ok")
    ]


class PageState:
    """Thread-safe snapshot of the wizard's server-held state."""

    def __init__(self):
        self._lock = threading.Lock()
        self._mode = "install"
        self._screen = "detect"
        self._form = {}
        self._detect = {"items": [], "components": []}
        self._defaults = {}
        self._validation = {}
        self._uninstall_detect = {"items": [], "components": []}
        self._uninstall_form = dict(UNINSTALL_DEFAULT_FORM)

    def snapshot(self):
        with self._lock:
            detect = self._uninstall_detect if self._mode == "uninstall" else self._detect
            return {
                "mode": self._mode,
                "screen": self._screen,
                "form": dict(self._form),
                "detect": {
                    "items": list(detect["items"]),
                    "components": list(detect["components"]),
                },
                "defaults": dict(self._defaults),
                "validation": {field: dict(result) for field, result in self._validation.items()},
                "uninstall": {"form": dict(self._uninstall_form)},
            }

    def set_mode(self, mode):
        """Switch mode and reset every uncommitted form draft and detection."""
        with self._lock:
            self._mode = mode
            self._screen = "detect"
            self._form = {}
            self._detect = {"items": [], "components": []}
            self._defaults = {}
            self._validation = {}
            self._uninstall_detect = {"items": [], "components": []}
            self._uninstall_form = dict(UNINSTALL_DEFAULT_FORM)

    def update_form(self, fields):
        with self._lock:
            self._form.update(fields)

    def set_form(self, fields):
        """Replace the install draft with the exact validated override set.

        Omitted/blank fields are not stored, so a refresh falls back to the
        driver's defaults instead of resurrecting a cleared override.
        """
        with self._lock:
            self._form = dict(fields)

    def drop_form_fields(self, names):
        with self._lock:
            for name in names:
                self._form.pop(name, None)

    def record_detect(self, items, components, defaults=None):
        with self._lock:
            self._detect = {"items": list(items), "components": list(components)}
            self._defaults = dict(defaults or {})

    def record_validation(self, fields):
        with self._lock:
            self._validation = {
                event["field"]: {"ok": event["ok"], "reason": event["reason"]}
                for event in fields
            }

    def update_uninstall_form(self, fields):
        with self._lock:
            self._uninstall_form.update(fields)

    def record_uninstall_detect(self, components):
        """Store detected install status and default the checklist to all installed."""
        with self._lock:
            self._uninstall_detect = {"items": [], "components": list(components)}
            installed = _installed_components(self._uninstall_detect["components"])
            self._uninstall_form = dict(self._uninstall_form, components=",".join(installed))

    def uninstall_plan(self):
        """Compile the server-held uninstall choices into driver options.

        Only component enums and booleans live here; deletion paths never come
        from the client. Data directory deletion stays off until the second
        confirmation is stored in the same server state.
        """
        with self._lock:
            form = dict(self._uninstall_form)
            installed = _installed_components(self._uninstall_detect["components"])
            raw = form.get("components")
            chosen = raw.split(",") if isinstance(raw, str) and raw else []
            selected = [entry for entry in UNINSTALL_COMPONENTS if entry in installed and entry in chosen]
            if not selected:
                raise ValueError("没有选择要卸载的组件")
            if form.get("purge_data") and not form.get("data_confirm"):
                raise ValueError("删除数据目录需要二次确认")
            purge_data = bool(form.get("purge_data") and form.get("data_confirm"))
            purge = bool(form.get("purge") or purge_data)
            keep = [entry for entry in UNINSTALL_COMPONENTS if entry not in selected]
            return {"selected": selected, "keep": keep, "purge": purge, "purge_data": purge_data}
