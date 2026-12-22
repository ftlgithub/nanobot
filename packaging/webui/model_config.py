"""Shared model configuration helper for the installer wizard.

Standard library only. Used both as a CLI (``detect`` / ``fetch`` /
``write``) by install-stack.sh and as an import by the installer WebUI
server. Never imports ``nanobot`` and never echoes API keys.
"""

from __future__ import annotations

import argparse
import copy
import datetime
import http.client
import json
import os
import re
import shutil
import socket
import stat
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request
from typing import Any, NoReturn, Optional

DEFAULT_TIMEOUT = 10.0
MAX_RESPONSE_BYTES = 1_048_576
MAX_MODELS = 500
MAX_REDIRECTS = 3
API_KEY_ENV = "NANOBOT_MODEL_API_KEY"

# Built-in provider keys from nanobot/config/schema.py (ProvidersConfig) and
# nanobot/providers/registry.py. convert_extra_providers() raises when a custom
# provider key collides with any of these names.
BUILTIN_PROVIDER_NAMES = frozenset(
    {
        "custom",
        "azure_openai",
        "bedrock",
        "anthropic",
        "openai",
        "openrouter",
        "orcarouter",
        "shengsuanyun",
        "assemblyai",
        "huggingface",
        "skywork",
        "deepseek",
        "groq",
        "zhipu",
        "dashscope",
        "modelscope",
        "vllm",
        "ollama",
        "lm_studio",
        "atomic_chat",
        "ovms",
        "gemini",
        "moonshot",
        "kimi_coding",
        "minimax",
        "minimax_anthropic",
        "mistral",
        "stepfun",
        "xiaomi_mimo",
        "longcat",
        "ant_ling",
        "aihubmix",
        "siliconflow",
        "edenai",
        "novita",
        "volcengine",
        "volcengine_coding_plan",
        "byteplus",
        "byteplus_coding_plan",
        "openai_codex",
        "xai_grok",
        "github_copilot",
        "qianfan",
        "nvidia",
        "opencode",
        "opencode_zen",
        "opencode_go",
    }
)

_REDIRECT_STATUSES = (301, 302, 303, 307, 308)


class ModelConfigError(Exception):
    """A user-facing model configuration failure with a Chinese message."""

    def __init__(self, message: str, code: str = "error") -> None:
        super().__init__(message)
        self.message = message
        self.code = code


def _has_control_or_space(text: str) -> bool:
    return any(ord(ch) < 32 or ord(ch) == 127 or ch.isspace() for ch in text)


def normalize_api_base(raw: Any) -> str:
    """Validate an OpenAI-compatible API base URL and return its canonical form."""
    if not isinstance(raw, str):
        raise ModelConfigError("模型 API 地址无效：必须是文本", "invalid_url")
    text = raw.strip()
    if not text:
        raise ModelConfigError("模型 API 地址不能为空", "invalid_url")
    if _has_control_or_space(text):
        raise ModelConfigError("模型 API 地址无效：不能包含空白或控制字符", "invalid_url")
    try:
        parts = urllib.parse.urlsplit(text)
    except ValueError:
        raise ModelConfigError("模型 API 地址格式无效", "invalid_url") from None
    scheme = parts.scheme.lower()
    if scheme not in ("http", "https"):
        raise ModelConfigError(
            "模型 API 地址仅支持 http:// 或 https://", "invalid_url"
        )
    if not parts.netloc or parts.hostname is None:
        raise ModelConfigError("模型 API 地址缺少主机名", "invalid_url")
    try:
        parts.port
    except ValueError:
        raise ModelConfigError("模型 API 地址端口无效", "invalid_url") from None
    if parts.username is not None or parts.password is not None:
        raise ModelConfigError("模型 API 地址不能包含用户名或密码", "invalid_url")
    if parts.query or parts.fragment:
        raise ModelConfigError("模型 API 地址不能包含查询参数或片段", "invalid_url")
    path = parts.path or ""
    while path.endswith("/"):
        path = path[:-1]
    if path.lower().endswith("/models"):
        path = path[: -len("/models")]
        while path.endswith("/"):
            path = path[:-1]
    return urllib.parse.urlunsplit((scheme, parts.netloc, path, "", ""))


def models_endpoint(api_base: Any) -> str:
    """Return the canonical ``<apiBase>/models`` endpoint URL."""
    return normalize_api_base(api_base) + "/models"


class _NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def _timeout_text(timeout: float) -> str:
    if timeout == int(timeout):
        return str(int(timeout))
    return str(timeout)


def _timeout_error(timeout: float) -> ModelConfigError:
    return ModelConfigError(
        "请求模型服务超时（%s 秒）" % _timeout_text(timeout), "timeout"
    )


def _read_limited(stream: Any, limit: int, already_read: int) -> tuple[bytes, int]:
    remaining = limit - already_read
    if remaining < 0:
        raise ModelConfigError(
            "模型服务响应体超过大小上限（%d 字节）" % limit, "response_too_large"
        )
    chunks: list[bytes] = []
    total = 0
    while True:
        chunk = stream.read(65536)
        if not chunk:
            break
        total += len(chunk)
        if total > remaining:
            raise ModelConfigError(
                "模型服务响应体超过大小上限（%d 字节）" % limit,
                "response_too_large",
            )
        chunks.append(chunk)
    return b"".join(chunks), total


def _redirect_error(detail: str) -> ModelConfigError:
    return ModelConfigError("重定向被拒绝：" + detail, "redirect_rejected")


def _resolve_redirect(current_url: str, location: Any) -> str:
    if not isinstance(location, str):
        raise _redirect_error("重定向响应缺少有效的 Location 地址")
    text = location.strip()
    if not text or _has_control_or_space(text):
        raise _redirect_error("重定向地址无效")
    try:
        resolved = urllib.parse.urljoin(current_url, text)
        parts = urllib.parse.urlsplit(resolved)
        scheme = parts.scheme.lower()
        if scheme not in ("http", "https"):
            raise _redirect_error("仅允许跳转到 http:// 或 https:// 地址")
        if not parts.netloc or parts.hostname is None:
            raise _redirect_error("重定向地址缺少主机名")
        parts.port
    except ValueError:
        raise _redirect_error("重定向地址格式无效") from None
    return resolved


def _extract_models(data: Any, max_models: int) -> list[str]:
    if isinstance(data, list):
        items = data
    elif isinstance(data, dict):
        if isinstance(data.get("data"), list):
            items = data["data"]
        elif isinstance(data.get("models"), list):
            items = data["models"]
        else:
            raise ModelConfigError("模型服务返回的模型列表结构不符", "invalid_structure")
    else:
        raise ModelConfigError("模型服务返回的模型列表结构不符", "invalid_structure")

    models: list[str] = []
    seen: set[str] = set()
    invalid = 0
    for item in items:
        name: Optional[str] = None
        if isinstance(item, str):
            name = item.strip() or None
        elif isinstance(item, dict):
            raw_id = item.get("id")
            if isinstance(raw_id, str):
                name = raw_id.strip() or None
            elif isinstance(raw_id, (int, float)) and not isinstance(raw_id, bool):
                name = str(raw_id)
        if name:
            if name not in seen:
                seen.add(name)
                models.append(name)
                if len(models) >= max_models:
                    break
        else:
            invalid += 1
    if not models:
        if invalid or items:
            raise ModelConfigError("模型服务返回的模型列表结构不符", "invalid_structure")
        raise ModelConfigError("模型列表为空，请检查 API 地址或模型服务", "empty_models")
    return models


def fetch_models(
    api_base: Any,
    api_key: Optional[str] = None,
    *,
    timeout: float = DEFAULT_TIMEOUT,
    max_bytes: int = MAX_RESPONSE_BYTES,
    max_models: int = MAX_MODELS,
) -> list[str]:
    """Fetch the model list from ``GET <apiBase>/models`` with hardened redirects."""
    normalized = normalize_api_base(api_base)
    try:
        timeout_value = float(timeout)
    except (TypeError, ValueError):
        raise ModelConfigError("超时时间无效", "invalid_argument") from None
    if timeout_value <= 0:
        raise ModelConfigError("超时时间必须大于 0", "invalid_argument")
    if not isinstance(max_bytes, int) or max_bytes <= 0:
        raise ModelConfigError("响应大小上限无效", "invalid_argument")
    if not isinstance(max_models, int) or max_models <= 0:
        raise ModelConfigError("模型数量上限无效", "invalid_argument")
    key = api_key.strip() if isinstance(api_key, str) and api_key.strip() else None

    origin_host = (urllib.parse.urlsplit(normalized).hostname or "").lower()
    opener = urllib.request.build_opener(_NoRedirectHandler)
    current_url = normalized + "/models"
    redirects = 0
    total_read = 0

    while True:
        current_host = (urllib.parse.urlsplit(current_url).hostname or "").lower()
        headers = {
            "Accept": "application/json",
            "User-Agent": "nanobot-model-config/1",
        }
        if key and current_host == origin_host:
            headers["Authorization"] = "Bearer " + key
        request = urllib.request.Request(current_url, headers=headers, method="GET")

        try:
            response = opener.open(request, timeout=timeout_value)
        except urllib.error.HTTPError as err:
            try:
                status = err.code
                if status in _REDIRECT_STATUSES:
                    location_headers = err.headers
                    location = (
                        location_headers.get("Location")
                        if location_headers is not None
                        else None
                    )
                    try:
                        _body, used = _read_limited(err, max_bytes, total_read)
                    finally:
                        err.close()
                    total_read += used
                    target = _resolve_redirect(current_url, location)
                    redirects += 1
                    if redirects > MAX_REDIRECTS:
                        raise ModelConfigError(
                            "重定向次数过多（最多 %d 次）" % MAX_REDIRECTS,
                            "redirect_too_many",
                        )
                    current_url = target
                    continue
                err.close()
            except ModelConfigError:
                raise
            except (OSError, http.client.HTTPException):
                try:
                    err.close()
                except Exception:
                    pass
                raise ModelConfigError(
                    "无法连接模型服务，请检查地址与网络（连接失败）",
                    "connection_failed",
                ) from None
            if 300 <= status < 400:
                raise ModelConfigError(
                    "模型服务返回意外的重定向（HTTP %d），已拒绝" % status,
                    "redirect_rejected",
                )
            if status in (401, 403):
                raise ModelConfigError(
                    "鉴权失败（HTTP %d），请检查 API Key 是否正确" % status,
                    "auth_failed",
                )
            raise ModelConfigError(
                "模型服务返回错误（HTTP %d）" % status, "http_error"
            )
        except ModelConfigError:
            raise
        except (socket.timeout, TimeoutError):
            raise _timeout_error(timeout_value) from None
        except urllib.error.URLError as err:
            reason = getattr(err, "reason", None)
            if isinstance(reason, (socket.timeout, TimeoutError)) or "timed out" in str(
                reason
            ).lower():
                raise _timeout_error(timeout_value) from None
            raise ModelConfigError(
                "无法连接模型服务，请检查地址与网络（连接失败）",
                "connection_failed",
            ) from None
        except (http.client.HTTPException, OSError):
            raise ModelConfigError(
                "无法连接模型服务，请检查地址与网络（连接失败）",
                "connection_failed",
            ) from None

        try:
            status = response.getcode()
            if status is not None and not (200 <= status < 300):
                raise ModelConfigError(
                    "模型服务返回错误（HTTP %d）" % status, "http_error"
                )
            body, used = _read_limited(response, max_bytes, total_read)
            total_read += used
        except ModelConfigError:
            raise
        except (OSError, http.client.HTTPException):
            raise ModelConfigError(
                "无法连接模型服务，请检查地址与网络（连接失败）",
                "connection_failed",
            ) from None
        finally:
            response.close()

        if isinstance(body, str):  # pragma: no cover - defensive type guard
            body = body.encode("utf-8")
        try:
            text = body.decode("utf-8")
        except UnicodeDecodeError:
            raise ModelConfigError(
                "模型服务返回的不是有效 JSON", "invalid_json"
            ) from None
        try:
            parsed = json.loads(text)
        except ValueError:
            raise ModelConfigError(
                "模型服务返回的不是有效 JSON", "invalid_json"
            ) from None
        return _extract_models(parsed, max_models)


def _load_config_object(path: str, *, for_write: bool = False) -> dict[str, Any]:
    suffix = "，未修改原文件" if for_write else ""
    try:
        with open(path, encoding="utf-8") as handle:
            text = handle.read()
    except OSError:
        raise ModelConfigError(
            "无法读取配置文件：%s%s" % (path, suffix), "config_unreadable"
        ) from None
    try:
        data = json.loads(text)
    except ValueError:
        raise ModelConfigError(
            "配置文件不是有效 JSON：%s%s" % (path, suffix), "config_invalid_json"
        ) from None
    if not isinstance(data, dict):
        raise ModelConfigError(
            "配置文件根节点必须是 JSON 对象：%s%s" % (path, suffix),
            "config_invalid_json",
        )
    return data


def _resolve_existing_model(data: dict[str, Any]) -> Optional[dict[str, Any]]:
    providers = data.get("providers")
    if not isinstance(providers, dict):
        providers = {}
    agents = data.get("agents")
    defaults = agents.get("defaults") if isinstance(agents, dict) else {}
    if not isinstance(defaults, dict):
        defaults = {}
    presets = data.get("modelPresets")
    if not isinstance(presets, dict):
        alt = data.get("model_presets")
        presets = alt if isinstance(alt, dict) else {}

    def pick(model: Any, provider: Any, preset_name: Optional[str]) -> Optional[dict[str, Any]]:
        if not isinstance(provider, str):
            return None
        provider_name = provider.strip()
        if not provider_name or provider_name == "auto":
            return None
        provider_conf = providers.get(provider_name)
        if not isinstance(provider_conf, dict):
            return None
        raw_base = provider_conf.get("apiBase")
        if raw_base is None:
            raw_base = provider_conf.get("api_base")
        if not isinstance(raw_base, str) or not raw_base.strip():
            return None
        try:
            api_base = normalize_api_base(raw_base)
        except ModelConfigError:
            return None
        api_key = provider_conf.get("apiKey")
        if api_key is None:
            api_key = provider_conf.get("api_key")
        has_api_key = isinstance(api_key, str) and bool(api_key.strip())
        model_name = model.strip() if isinstance(model, str) and model.strip() else None
        return {
            "api_base": api_base,
            "provider": provider_name,
            "preset": preset_name,
            "model": model_name,
            "has_api_key": has_api_key,
        }

    model_preset = defaults.get("modelPreset")
    if not isinstance(model_preset, str) or not model_preset.strip():
        model_preset = defaults.get("model_preset")
    preset_name = (
        model_preset.strip()
        if isinstance(model_preset, str) and model_preset.strip()
        else None
    )
    if preset_name and preset_name.casefold() != "default":
        entry = presets.get(preset_name)
        if isinstance(entry, dict):
            provider = entry.get("provider")
            if not isinstance(provider, str) or not provider.strip() or provider.strip() == "auto":
                provider = defaults.get("provider")
            model = entry.get("model")
            if not isinstance(model, str) or not model.strip():
                model = defaults.get("model")
            result = pick(model, provider, preset_name)
            if result is not None:
                return result

    result = pick(defaults.get("model"), defaults.get("provider"), None)
    if result is not None:
        return result
    return None


def detect_config(
    data_dir: Optional[Any] = None, *, home: Optional[Any] = None
) -> dict[str, Any]:
    """Detect an existing model configuration without ever returning the key."""
    candidates: list[str] = []
    if data_dir is not None and os.fspath(data_dir):
        candidates.append(os.path.join(os.fspath(data_dir), "config.json"))
    home_dir = os.fspath(home) if home is not None else os.path.expanduser("~")
    home_config = os.path.join(home_dir, ".nanobot", "config.json")
    if home_config not in candidates:
        candidates.append(home_config)

    for path in candidates:
        if not os.path.isfile(path):
            continue
        data = _load_config_object(path)
        resolved = _resolve_existing_model(data)
        if resolved is None:
            continue
        payload = {
            "ok": True,
            "found": True,
            "source": path,
            "api_base": resolved["api_base"],
            "provider": resolved["provider"],
            "preset": resolved["preset"],
            "model": resolved["model"],
            "has_api_key": resolved["has_api_key"],
        }
        return payload

    return {
        "ok": True,
        "found": False,
        "source": None,
        "api_base": None,
        "provider": None,
        "preset": None,
        "model": None,
        "has_api_key": False,
    }


def _ensure_mapping(parent: dict[str, Any], key: str, label: str) -> dict[str, Any]:
    value = parent.get(key)
    if value is None:
        value = {}
        parent[key] = value
    elif not isinstance(value, dict):
        raise ModelConfigError(
            "配置文件字段 %s 类型不正确，未修改原文件" % label, "config_invalid"
        )
    return value


def _provider_name_conflict(candidate: str, providers: dict[str, Any]) -> bool:
    normalized = candidate.replace("-", "_").lower()
    if normalized in BUILTIN_PROVIDER_NAMES:
        return True
    for name in providers:
        if isinstance(name, str) and name.replace("-", "_").lower() == normalized:
            return True
    return False


def _choose_provider_name(
    providers: dict[str, Any], normalized_base: str
) -> str:
    for name, conf in providers.items():
        if not isinstance(name, str) or not isinstance(conf, dict):
            continue
        raw_base = conf.get("apiBase")
        if raw_base is None:
            raw_base = conf.get("api_base")
        if not isinstance(raw_base, str):
            continue
        try:
            if normalize_api_base(raw_base) == normalized_base:
                return name
        except ModelConfigError:
            continue

    host = (urllib.parse.urlsplit(normalized_base).hostname or "").lower()
    slug = re.sub(r"[^a-z0-9_-]+", "-", host).strip("-_")
    base = "custom-" + (slug or "provider")
    if len(base) > 56:
        base = base[:56].rstrip("-_") or "custom-provider"
    candidate = base
    suffix = 2
    while _provider_name_conflict(candidate, providers):
        candidate = "%s-%d" % (base, suffix)
        suffix += 1
    return candidate


def _clean_model_name(model: Any) -> str:
    if not isinstance(model, str):
        raise ModelConfigError("模型名称无效：必须是文本", "invalid_model")
    cleaned = model.strip()
    if not cleaned:
        raise ModelConfigError("模型名称不能为空", "invalid_model")
    if any(ord(ch) < 32 or ord(ch) == 127 for ch in cleaned):
        raise ModelConfigError("模型名称包含无效字符", "invalid_model")
    return cleaned


def write_config(
    config_path: Any,
    *,
    api_base: Any,
    model: Any,
    api_key: Optional[str] = None,
    display_name: Optional[str] = None,
) -> dict[str, Any]:
    """Merge model provider/preset/defaults into config.json atomically."""
    path = os.fspath(config_path)
    if not isinstance(path, str) or not path:
        raise ModelConfigError("配置文件路径无效", "invalid_argument")
    normalized_base = normalize_api_base(api_base)
    model_name = _clean_model_name(model)
    key: Optional[str] = None
    if api_key is not None:
        if not isinstance(api_key, str):
            raise ModelConfigError("API Key 格式无效", "invalid_argument")
        if api_key.strip():
            key = api_key.strip()

    existed = os.path.exists(path)
    if existed and not os.path.isfile(path):
        raise ModelConfigError(
            "配置文件路径不是普通文件：%s" % path, "config_invalid"
        )
    existing: dict[str, Any] = {}
    if existed:
        existing = _load_config_object(path, for_write=True)
    merged = copy.deepcopy(existing)

    providers = _ensure_mapping(merged, "providers", "providers")
    provider_name = _choose_provider_name(providers, normalized_base)
    host = (urllib.parse.urlsplit(normalized_base).hostname or "").lower()
    provider_entry = providers.get(provider_name)
    if not isinstance(provider_entry, dict):
        provider_entry = {}
    if isinstance(display_name, str) and display_name.strip():
        provider_entry["displayName"] = display_name.strip()
    elif not (
        isinstance(provider_entry.get("displayName"), str)
        and provider_entry["displayName"].strip()
    ):
        provider_entry["displayName"] = host or provider_name
    provider_entry["apiBase"] = normalized_base
    api = provider_entry.get("api")
    if not isinstance(api, dict):
        api = {}
    api["supportedApis"] = ["chat_completions"]
    api["preferredApi"] = "chat_completions"
    provider_entry["api"] = api
    if key is not None:
        provider_entry["apiKey"] = key
    providers[provider_name] = provider_entry

    presets = _ensure_mapping(merged, "modelPresets", "modelPresets")
    base_preset = model_name
    candidate = base_preset
    suffix = 2
    preset_name = candidate
    while True:
        if candidate.casefold() == "default":
            conflict = True
        else:
            existing_key = None
            for name in presets:
                if isinstance(name, str) and name.casefold() == candidate.casefold():
                    existing_key = name
                    break
            if existing_key is None:
                preset_name = candidate
                break
            existing_preset = presets.get(existing_key)
            if (
                isinstance(existing_preset, dict)
                and existing_preset.get("model") == model_name
                and existing_preset.get("provider") == provider_name
            ):
                preset_name = existing_key
                break
            conflict = True
        if conflict:
            candidate = "%s-%d" % (base_preset, suffix)
            suffix += 1
    preset_entry = presets.get(preset_name)
    if not isinstance(preset_entry, dict):
        preset_entry = {}
    preset_entry["model"] = model_name
    preset_entry["provider"] = provider_name
    presets[preset_name] = preset_entry

    agents = _ensure_mapping(merged, "agents", "agents")
    defaults = _ensure_mapping(agents, "defaults", "agents.defaults")
    defaults["modelPreset"] = preset_name
    defaults["model"] = model_name
    defaults["provider"] = provider_name

    changed = (not existed) or (merged != existing)
    result: dict[str, Any] = {
        "ok": True,
        "changed": changed,
        "config_path": path,
        "provider": provider_name,
        "preset": preset_name,
        "model": model_name,
        "api_base": normalized_base,
        "backup_path": None,
        "message": "已写入模型配置" if changed else "配置内容未变化，无需写入",
    }
    if not changed:
        return result

    if existed:
        stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
        backup_path = "%s.bak.%s" % (path, stamp)
        counter = 2
        while os.path.exists(backup_path):
            backup_path = "%s.bak.%s-%d" % (path, stamp, counter)
            counter += 1
        try:
            shutil.copy2(path, backup_path)
        except OSError:
            raise ModelConfigError(
                "无法备份配置文件，已取消写入：%s" % path, "backup_failed"
            ) from None
        result["backup_path"] = backup_path

    parent = os.path.dirname(os.path.abspath(path)) or "."
    tmp_path: Optional[str] = None
    try:
        os.makedirs(parent, exist_ok=True)
        fd, tmp_path = tempfile.mkstemp(
            prefix=".config.json.", suffix=".tmp", dir=parent
        )
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(merged, handle, ensure_ascii=False, indent=2)
            handle.write("\n")
            handle.flush()
            os.fsync(handle.fileno())
        try:
            if existed:
                mode = stat.S_IMODE(os.stat(path).st_mode)
            else:
                mode = 0o600
            os.chmod(tmp_path, mode)
        except OSError:
            pass
        os.replace(tmp_path, path)
        tmp_path = None
    except ModelConfigError:
        raise
    except OSError:
        raise ModelConfigError(
            "无法写入配置文件：%s" % path, "write_failed"
        ) from None
    finally:
        if tmp_path and os.path.exists(tmp_path):
            try:
                os.unlink(tmp_path)
            except OSError:
                pass
    return result


class _ArgumentParser(argparse.ArgumentParser):
    def error(self, message: str) -> NoReturn:
        # Never echo raw argv back: a caller could have passed a secret.
        self.exit(2, "参数错误：命令行参数无效或不支持，请查看 --help\n")


def _build_parser() -> argparse.ArgumentParser:
    parser = _ArgumentParser(
        prog="model_config.py",
        description="安装向导模型配置共享模块（仅标准库）",
    )
    sub = parser.add_subparsers(
        dest="command", required=True, parser_class=_ArgumentParser
    )

    detect_parser = sub.add_parser("detect", help="检测已有模型配置（不返回 key）")
    detect_parser.add_argument("--data-dir", default=None, help="目标数据目录")

    fetch_parser = sub.add_parser("fetch", help="拉取模型列表")
    fetch_parser.add_argument("--api-base", required=True, help="OpenAI 兼容 API Base URL")
    fetch_parser.add_argument(
        "--timeout",
        type=float,
        default=DEFAULT_TIMEOUT,
        help="请求超时秒数（默认 10）",
    )

    write_parser = sub.add_parser("write", help="合并写入模型配置")
    target = write_parser.add_mutually_exclusive_group(required=True)
    target.add_argument("--config", help="目标 config.json 路径")
    target.add_argument("--data-dir", help="目标数据目录（写入其下 config.json）")
    write_parser.add_argument("--api-base", required=True, help="OpenAI 兼容 API Base URL")
    write_parser.add_argument("--model", required=True, help="模型名称")
    return parser


def _emit(payload: dict[str, Any], *, error: bool = False) -> None:
    sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
    sys.stdout.flush()
    if error:
        sys.stderr.write(str(payload.get("error") or "模型配置操作失败") + "\n")
        sys.stderr.flush()


def _env_api_key() -> Optional[str]:
    raw = os.environ.get(API_KEY_ENV)
    if raw is None:
        return None
    stripped = raw.strip()
    return stripped or None


def main(argv: Optional[list[str]] = None) -> int:
    parser = _build_parser()
    args = parser.parse_args(argv)
    try:
        if args.command == "detect":
            payload = detect_config(args.data_dir)
            _emit(payload)
            return 0
        if args.command == "fetch":
            api_base = normalize_api_base(args.api_base)
            models = fetch_models(
                api_base, _env_api_key(), timeout=args.timeout
            )
            payload = {
                "ok": True,
                "api_base": api_base,
                "endpoint": api_base + "/models",
                "models": models,
                "count": len(models),
            }
            _emit(payload)
            return 0
        if args.command == "write":
            config_path = args.config
            if not config_path:
                config_path = os.path.join(args.data_dir, "config.json")
            payload = write_config(
                config_path,
                api_base=args.api_base,
                model=args.model,
                api_key=_env_api_key(),
            )
            _emit(payload)
            return 0
    except ModelConfigError as err:
        _emit({"ok": False, "error": err.message, "code": err.code}, error=True)
        return 1
    except Exception:
        _emit(
            {
                "ok": False,
                "error": "模型配置操作失败，请稍后重试",
                "code": "internal_error",
            },
            error=True,
        )
        return 1
    _emit({"ok": False, "error": "未知子命令", "code": "invalid_argument"}, error=True)
    return 2


if __name__ == "__main__":
    sys.exit(main())
