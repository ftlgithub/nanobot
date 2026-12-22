"""Server-side page state for the installer WebUI.

The frontend is a renderer: a refresh re-reads this snapshot instead of
replaying browser memory. Install and uninstall keep their own detect result
and form draft in the same record, and a mode switch resets both drafts.
"""

import os
import sys
import threading

UNINSTALL_COMPONENTS = ("gateway", "tts", "stt", "asr")
UNINSTALL_DEFAULT_FORM = {"components": "", "purge": False, "purge_data": False, "data_confirm": False}


def _installed_components(components):
    return [
        entry["id"]
        for entry in components
        if entry.get("id") in UNINSTALL_COMPONENTS and entry.get("ok")
    ]


def _empty_model():
    return {
        "api_base": "",
        "provider": "",
        "preset": "",
        "model": "",
        "has_api_key": False,
        "source": "",
        "models": [],
        "selected": "",
        "status": "idle",
        "message": "",
        "existing_model": "",
    }


def _normalize_api_base(raw):
    if not isinstance(raw, str) or not raw.strip():
        return ""
    try:
        webui_dir = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        if webui_dir not in sys.path:
            sys.path.insert(0, webui_dir)
        import model_config

        return model_config.normalize_api_base(raw)
    except Exception:
        return ""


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
        self._model = _empty_model()
        self._model_api_key = ""
        self._detected_api_key = ""
        self._detected_api_base = ""
        self._detected_has_api_key = False

    def _model_snapshot_locked(self):
        model = dict(self._model)
        model["models"] = list(self._model["models"])
        model["has_api_key"] = bool(
            self._model_api_key or self._detected_api_key or self._detected_has_api_key
        )
        return model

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
                "model": self._model_snapshot_locked(),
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
            self._model = _empty_model()
            self._model_api_key = ""
            self._detected_api_key = ""
            self._detected_api_base = ""
            self._detected_has_api_key = False

    def _sync_model_fields_locked(self, fields):
        base = fields.get("model_api_base")
        if isinstance(base, str) and base:
            self._model["api_base"] = base
        model_id = fields.get("model_id")
        if isinstance(model_id, str) and model_id:
            self._model["model"] = model_id
            self._model["selected"] = model_id

    def update_form(self, fields):
        with self._lock:
            self._form.update(fields)
            self._sync_model_fields_locked(fields)

    def set_form(self, fields):
        """Replace the install draft with the exact validated override set.

        Omitted/blank fields are not stored, so a refresh falls back to the
        driver's defaults instead of resurrecting a cleared override.
        """
        with self._lock:
            self._form = dict(fields)
            self._sync_model_fields_locked(fields)

    def drop_form_fields(self, names):
        with self._lock:
            for name in names:
                self._form.pop(name, None)

    def set_model_api_key(self, key):
        if not isinstance(key, str):
            return
        key = key.strip()
        if not key:
            return
        with self._lock:
            self._model_api_key = key

    def has_model_api_key(self):
        with self._lock:
            return bool(
                self._model_api_key or self._detected_api_key or self._detected_has_api_key
            )

    def session_model_api_key(self):
        with self._lock:
            return self._model_api_key

    def model_snapshot(self):
        with self._lock:
            return self._model_snapshot_locked()

    def record_model_detection(
        self,
        *,
        found,
        source,
        api_base,
        provider,
        preset,
        model,
        has_api_key,
        api_key,
        models,
        selected,
        status,
        message,
    ):
        with self._lock:
            self._model = _empty_model()
            self._model.update(
                {
                    "api_base": api_base or "",
                    "provider": provider or "",
                    "preset": preset or "",
                    "model": model or "",
                    "source": source or "",
                    "models": list(models or []),
                    "selected": selected or "",
                    "status": status,
                    "message": message,
                    "existing_model": (model or "") if found else "",
                }
            )
            self._detected_api_base = (api_base or "") if found else ""
            self._detected_api_key = (
                api_key.strip() if found and isinstance(api_key, str) else ""
            )
            self._detected_has_api_key = bool(found and has_api_key)

    def record_model_error(self, message):
        with self._lock:
            self._model = _empty_model()
            self._model["status"] = "error"
            self._model["message"] = message
            self._detected_api_key = ""
            self._detected_api_base = ""
            self._detected_has_api_key = False

    def record_model_fetch(self, *, api_base, models, selected, status, message):
        with self._lock:
            self._model["api_base"] = api_base or ""
            self._model["models"] = list(models or [])
            self._model["selected"] = selected or ""
            self._model["status"] = status
            self._model["message"] = message
            if status == "ok" and selected:
                self._model["model"] = selected

    def _model_api_key_locked(self, api_base):
        if self._model_api_key:
            return self._model_api_key
        if not self._detected_api_key or not self._detected_api_base:
            return None
        if _normalize_api_base(api_base) == self._detected_api_base:
            return self._detected_api_key
        return None

    def model_api_key_for(self, api_base):
        with self._lock:
            return self._model_api_key_locked(api_base)

    def effective_model_api_key(self):
        with self._lock:
            candidate = self._form.get("model_api_base") or self._model.get("api_base") or ""
            return self._model_api_key_locked(candidate)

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
