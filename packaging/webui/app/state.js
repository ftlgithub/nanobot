// Pure page model for the installer WebUI: state JSON in, renderable data out.
//
// No DOM and no fetch live here; app.js owns those. The server holds the page
// state (GET /api/state), so every function below is a deterministic mapping
// from a server snapshot plus a small local view (current screen, component
// selection, draft field values) to what a screen shows. node --test drives
// this module directly.

export const STEPS = [
  { id: "detect", label: "1 检测" },
  { id: "select", label: "2 选择" },
  { id: "params", label: "3 参数" },
  { id: "summary", label: "4 确认" },
  { id: "progress", label: "5 执行" },
  { id: "result", label: "6 结果" },
];

export const PRE_TASK_SCREENS = ["detect", "select", "params", "summary"];
export const ACTIVE_SCREENS = ["detect", "select", "params", "summary", "progress", "result"];

export const UNINSTALL_STEPS = [
  { id: "detect", label: "1 检测" },
  { id: "select", label: "2 清单" },
  { id: "options", label: "3 选项" },
  { id: "summary", label: "4 确认" },
  { id: "progress", label: "5 执行" },
  { id: "result", label: "6 结果" },
];

export const UNINSTALL_PRE_TASK_SCREENS = ["detect", "select", "options", "summary"];
export const UNINSTALL_ACTIVE_SCREENS = ["detect", "select", "options", "summary", "progress", "result"];

export const UNINSTALL_COMPONENT_ORDER = ["gateway", "tts", "stt", "asr"];

export const UNINSTALL_COMPONENTS = {
  gateway: { title: "网关", desc: "PM2 应用 / 守护进程 / systemd 单元" },
  tts: { title: "TTS 语音合成", desc: "PM2 应用 / systemd 单元 / 程序目录" },
  stt: { title: "STT 语音转写", desc: "PM2 应用 / systemd 单元 / 程序目录" },
  asr: { title: "ASR 语音识别", desc: "容器 qwen3-asr / 程序目录" },
};

const UNINSTALL_SHORT = { gateway: "网关", tts: "TTS", stt: "STT", asr: "ASR" };

// Component order and the copy the prototype shows. The availability itself
// always comes from the driver's detect events, never from this table.
export const COMPONENT_ORDER = ["main", "extras", "tts", "asr"];

export const COMPONENTS = {
  main: { title: "耘智管家主程序", desc: "网关、WebUI、扩展对接 · 已安装将复用/升级" },
  extras: { title: "extras", desc: "内部 skill / CLI App / MCP · 约 6 MB" },
  tts: { title: "TTS 语音合成", desc: "Qwen3-TTS 1.7B · GPU1 · 约 13 GB 磁盘 · 需先解压 voice/ 包到 /opt/" },
  asr: { title: "ASR 语音识别", desc: "Qwen3-ASR-0.6B · vLLM · GPU1 · 需先解压 voice/ 包到 /opt/" },
};

const COMPONENT_SHORT = { main: "主程序", extras: "extras", tts: "TTS", asr: "ASR" };

// Mirrors screen_select in install-stack.sh: main plus every supported voice
// component starts checked, extras starts unchecked. It moves to the driver
// once the protocol exposes defaults.
const DEFAULT_SELECTION = ["main", "tts", "asr"];

export const FIELDS = [
  { name: "prefix", label: "安装目录", type: "text", card: "main" },
  { name: "data_dir", label: "数据目录", type: "text", card: "main" },
  { name: "gw_port", label: "网关端口", type: "number", card: "main" },
  { name: "ws_port", label: "WS 端口", type: "number", card: "main" },
  { name: "model_api_base", label: "模型服务 URL", type: "text", card: "model", full: true, needs: "main" },
  { name: "model_api_key", label: "API Key（可选）", type: "password", card: "model", needs: "main" },
  { name: "model_id", label: "默认模型", type: "text", card: "model", needs: "main" },
  { name: "tts_dir", label: "TTS 目录", type: "text", card: "voice", full: true, needs: "tts" },
  {
    name: "tts_host",
    label: "TTS 绑定",
    type: "select",
    card: "voice",
    needs: "tts",
    options: [
      { value: "", label: "默认（由检测决定）" },
      { value: "127.0.0.1", label: "127.0.0.1（仅本机）" },
      { value: "0.0.0.0", label: "0.0.0.0（局域网）" },
    ],
  },
  { name: "tts_port", label: "TTS 端口", type: "number", card: "voice", needs: "tts" },
  { name: "asr_dir", label: "ASR 目录", type: "text", card: "voice", needs: "asr" },
  { name: "asr_model_dir", label: "ASR 模型目录", type: "text", card: "voice", needs: "asr" },
  { name: "asr_gpu", label: "ASR GPU", type: "number", card: "voice", needs: "asr" },
  { name: "asr_port", label: "ASR 端口", type: "number", card: "voice", needs: "asr" },
  {
    name: "resident_mode",
    label: "常驻方式",
    type: "select",
    card: "voice",
    options: [
      { value: "", label: "默认（由检测决定）" },
      { value: "pm2", label: "PM2（隔离管理）" },
      { value: "manual", label: "手工" },
    ],
  },
  {
    name: "lan_mode",
    label: "局域网网关访问",
    type: "select",
    card: "voice",
    options: [
      { value: "", label: "默认（开放局域网访问）" },
      { value: "on", label: "开放" },
      { value: "off", label: "关闭并还原" },
    ],
  },
];

const FIELD_NAMES = new Set(FIELDS.map((field) => field.name));
// Path fields that get a directory picker button in the WebUI.
export const PATH_FIELDS = new Set(["prefix", "data_dir", "tts_dir", "asr_dir", "asr_model_dir"]);

function normalizeDefaultValue(value) {
  if (typeof value === "string") return value;
  if (typeof value === "number" && Number.isFinite(value)) return String(value);
  return "";
}

// Driver detect defaults (already computed by install-stack.sh init_defaults).
export function stateDefaults(state = {}) {
  const raw = (state && state.defaults) || (state && state.detect && state.detect.defaults) || {};
  const out = {};
  for (const field of FIELDS) {
    // The API key is a secret: only a boolean may ever come back from the
    // server, so it can never enter the local view through defaults.
    if (field.name === "model_api_key") continue;
    const value = normalizeDefaultValue(raw[field.name]);
    if (value !== "") out[field.name] = value;
  }
  return out;
}

// Fill fields that are not present in the draft; existing keys (including an
// explicitly cleared "") stay untouched so the user can always clear a field
// and let the driver default apply.
export function mergeDefaults(state = {}, values = {}) {
  const resolved = { ...(values || {}) };
  const defaults = stateDefaults(state);
  for (const field of FIELDS) {
    if (!Object.prototype.hasOwnProperty.call(resolved, field.name) && defaults[field.name] != null) {
      resolved[field.name] = defaults[field.name];
    }
  }
  return resolved;
}

// Values that are actually in effect: empty/absent fields fall back to the
// defaults (matches driver validate/install behavior for blank fields).
export function effectiveValues(state = {}, values = {}) {
  const defaults = stateDefaults(state);
  const out = { ...(values || {}) };
  for (const field of FIELDS) {
    if (out[field.name] == null || out[field.name] === "") {
      out[field.name] = defaults[field.name] || "";
    }
  }
  return out;
}

// Pure model for GET /api/dirs: normalize the directory listing payload.
export function dirListModel(data = {}) {
  const raw = data && typeof data === "object" ? data : {};
  const path = typeof raw.path === "string" ? raw.path : "";
  const parent =
    typeof raw.parent === "string" && raw.parent && raw.parent !== path ? raw.parent : null;
  const home = typeof raw.home === "string" ? raw.home : "";
  const dirs = Array.isArray(raw.dirs)
    ? raw.dirs
        .filter((entry) => entry && typeof entry.name === "string" && typeof entry.path === "string")
        .map((entry) => ({ name: entry.name, path: entry.path }))
    : [];
  return {
    path,
    parent,
    home,
    dirs,
    empty: dirs.length === 0,
    truncated: Boolean(raw.truncated),
  };
}

// Target of the “上一级” action, or null at the filesystem root.
export function dirUpTarget(model = {}) {
  const parent = model && typeof model.parent === "string" ? model.parent : "";
  if (!parent || parent === model.path) return null;
  return parent;
}

// Path filled into the form when “选择此目录” is confirmed.
export function dirChoicePath(model = {}) {
  return model && typeof model.path === "string" ? model.path : "";
}

const FIELDS_BY_COMPONENT = {
  main: ["data_dir", "gw_port", "ws_port", "model_api_base", "model_id"],
  tts: ["tts_dir", "tts_port", "tts_host"],
  asr: ["asr_dir", "asr_model_dir", "asr_gpu", "asr_port", "metax_image"],
};

const ITEM_PILLS = {
  ok: { tone: "ok", text: "✔ 通过" },
  warn: { tone: "warn", text: "⚠ 警告" },
  blocked: { tone: "err", text: "✘ 不可用" },
};

const SUMMARY_NOTE = "只操作本栈应用，不影响主机上其他 PM2 应用。";
const CONFIRM_NOTE = "影响范围：仅新增/更新上述应用；不修改其他 PM2 应用与 dump.pm2。";

function taskIsActive(task) {
  return Boolean(task && (task.status === "running" || task.status === "awaiting"));
}

function taskIsFinished(task) {
  return Boolean(task && (task.status === "succeeded" || task.status === "failed"));
}

function isUninstallMode(state = {}) {
  return state.mode === "uninstall";
}

export function screenOf(state = {}) {
  const task = state.task;
  if (taskIsActive(task)) return "progress";
  if (taskIsFinished(task)) return "result";
  const screens = isUninstallMode(state) ? UNINSTALL_ACTIVE_SCREENS : ACTIVE_SCREENS;
  return screens.includes(state.screen) ? state.screen : "detect";
}

export function stepsModel(screen, state = {}) {
  const task = state.task;
  const active = taskIsActive(task);
  const finished = taskIsFinished(task);
  const steps = isUninstallMode(state) ? UNINSTALL_STEPS : STEPS;
  const preTask = isUninstallMode(state) ? UNINSTALL_PRE_TASK_SCREENS : PRE_TASK_SCREENS;
  return steps.map((step) => {
    let enabled;
    if (task) {
      enabled = active ? step.id === "progress" : finished ? step.id === "result" : false;
    } else {
      enabled = preTask.includes(step.id);
    }
    return {
      id: step.id,
      label: step.label,
      on: step.id === screen,
      disabled: !enabled,
    };
  });
}

export function canNavigate(screen, state = {}) {
  return stepsModel(screen, state).some((step) => step.id === screen && !step.disabled);
}

export function parseComponents(text) {
  const picked = String(text || "")
    .split(",")
    .map((part) => part.trim());
  return COMPONENT_ORDER.filter((id) => picked.includes(id));
}

export function serializeComponents(selected) {
  return COMPONENT_ORDER.filter((id) => selected.includes(id)).join(",");
}

// Driver detect events: one entry per component with ok/reason. Missing ids
// stay unknown, and an unknown component is not installable.
export function availability(state = {}) {
  const map = {};
  for (const entry of (state.detect && state.detect.components) || []) {
    if (!COMPONENTS[entry.id]) continue;
    map[entry.id] = { ok: Boolean(entry.ok), reason: String(entry.reason || "") };
  }
  return map;
}

export function effectiveSelection(selected, available) {
  return COMPONENT_ORDER.filter((id) => selected.includes(id) && available[id] && available[id].ok);
}

// The model block of GET /api/state, normalized into what the card shows. The
// server never sends the key itself, only has_api_key.
function modelView(state = {}) {
  const raw = (state && state.model) || {};
  return {
    status: typeof raw.status === "string" && raw.status ? raw.status : "idle",
    message: String(raw.message || ""),
    models: Array.isArray(raw.models) ? raw.models.map(String) : [],
    selected: String(raw.selected || ""),
    provider: String(raw.provider || ""),
    preset: String(raw.preset || ""),
    model: String(raw.model || ""),
    apiBase: String(raw.api_base || ""),
    source: String(raw.source || ""),
    hasApiKey: Boolean(raw.has_api_key),
    loading: false,
  };
}

// The live model block on the view wins; without one (a freshly built view)
// the server snapshot is what the card should show.
function viewModelInfo(state = {}, view = {}) {
  const info = view && view.model;
  return info && Object.keys(info).length ? info : modelView(state);
}

export function initialView(state = {}) {
  if (isUninstallMode(state)) return initialUninstallView(state);
  const form = state.form || {};
  const defaults = stateDefaults(state);
  const values = {};
  for (const field of FIELDS) {
    const formValue = form[field.name];
    if (typeof formValue === "string" || typeof formValue === "number") {
      values[field.name] = String(formValue);
    } else if (Object.prototype.hasOwnProperty.call(defaults, field.name)) {
      values[field.name] = defaults[field.name];
    }
  }
  const model = modelView(state);
  if (!values.model_api_base && model.apiBase) values.model_api_base = model.apiBase;
  if (!values.model_id) {
    const pick = model.selected || model.model;
    if (pick) values.model_id = pick;
  }
  return {
    screen: screenOf(state),
    selected: form.components ? parseComponents(form.components) : DEFAULT_SELECTION.slice(),
    values,
    pending: null,
    validated: Object.keys(state.validation || {}).length > 0,
    model,
    modelTouched: false,
  };
}

export function hostLine(hostname, state = {}) {
  const os = (((state.detect || {}).items) || []).find((item) => item.id === "os");
  const parts = [hostname, os && os.value].filter(Boolean);
  return parts.join(" · ");
}

export function detectModel(state = {}) {
  const items = (((state.detect || {}).items) || []).map((raw) => {
    const stateName = ITEM_PILLS[raw.state] ? raw.state : "warn";
    return {
      id: String(raw.id || ""),
      label: String(raw.label || ""),
      value: String(raw.value || ""),
      state: stateName,
      pill: ITEM_PILLS[stateName],
      reason: String(raw.reason || ""),
    };
  });
  return { items, empty: items.length === 0 };
}

export function choiceModel(state = {}, selected = []) {
  const available = availability(state);
  return COMPONENT_ORDER.map((id) => {
    const info = available[id];
    const ok = Boolean(info && info.ok);
    return {
      id,
      title: COMPONENTS[id].title,
      desc: COMPONENTS[id].desc,
      checked: ok && selected.includes(id),
      disabled: !ok,
      reason: ok ? "" : info ? info.reason : "尚未检测",
      tag: !ok
        ? { tone: "err", text: "✘ 不可安装" }
        : id === "tts" || id === "asr"
          ? { tone: "ok", text: "✔ 可安装" }
          : null,
    };
  });
}

// Form fields that belong to the current selection. Always-on fields come
// first so tests and payloads do not depend on object key order.
export function activeFields(selected) {
  const names = ["prefix", "resident_mode", "lan_mode"];
  for (const component of COMPONENT_ORDER) {
    if (!selected.includes(component)) continue;
    for (const name of FIELDS_BY_COMPONENT[component] || []) {
      if (name !== "metax_image") names.push(name);
    }
  }
  return names;
}

// Fields the driver validates for a selection; metax_image and components
// have no input of their own but their errors are shown all the same.
export function relevantFields(selected) {
  const names = new Set([...activeFields(selected), "components"]);
  if (selected.includes("asr")) names.add("metax_image");
  return names;
}

export function fieldErrors(state = {}, selected = []) {
  const relevant = relevantFields(effectiveSelection(selected, availability(state)));
  const errors = {};
  for (const [name, result] of Object.entries(state.validation || {})) {
    if (!relevant.has(name) || !result || result.ok !== false) continue;
    errors[name] = String(result.reason || "校验未通过");
  }
  return errors;
}

export function fieldModel(view) {
  return FIELDS.map((field) => ({
    name: field.name,
    label: field.label,
    type: field.type,
    card: field.card,
    full: Boolean(field.full),
    path: PATH_FIELDS.has(field.name),
    options: field.options || [],
    value: view.values[field.name] || "",
    disabled: Boolean(field.needs && !view.selected.includes(field.needs)),
  }));
}

const UNCONFIGURED_MODEL = "未配置模型";

// The model card's own data: which control the model name needs, what the
// status line says, and whether a key already exists (never the key itself).
function modelCard(state = {}, view = {}, fields = []) {
  const info = viewModelInfo(state, view);
  const values = view.values || {};
  const loading = Boolean(info.loading);
  const models = Array.isArray(info.models) ? info.models.map(String) : [];
  const current = String(values.model_id || "");
  const hasApiKey = Boolean(info.hasApiKey || (state.model && state.model.has_api_key));
  const field = (name) => fields.find((entry) => entry.name === name) || { name, label: "", type: "text", value: "", options: [], error: "", disabled: false };
  const pickSource = field("model_id");
  const pick = models.length
    ? {
        ...pickSource,
        type: "select",
        options: models.map((model) => ({ value: model, label: model })),
        value: models.includes(current) ? current : models[0],
      }
    : { ...pickSource, type: "text", placeholder: "可手填模型名，或留空暂不配置" };
  let status;
  if (loading) status = { tone: "info", text: "获取中…" };
  else if (info.status === "error") status = { tone: "err", text: String(info.message || "获取模型列表失败") };
  else if (models.length) status = { tone: "ok", text: `已获取 ${models.length} 个模型` };
  else if (info.status === "ok") status = { tone: "plain", text: "服务未返回模型" };
  else if (info.status === "not_found") status = { tone: "plain", text: String(info.message || "未检测到已有模型配置") };
  else status = { tone: "plain", text: UNCONFIGURED_MODEL };
  let note = "";
  if (info.status === "error") note = "未能获取模型列表：可手动填写模型名，或留空暂不配置，不影响继续安装。";
  else if (info.status === "ok" && !models.length) note = "服务未返回模型：可手动填写模型名，或留空暂不配置。";
  return {
    id: "model",
    title: "模型配置",
    fields: [field("model_api_base"), { ...field("model_api_key"), type: "password" }, pick],
    status,
    source: info.source ? `来自已有配置：${info.source}` : "",
    keyHint: hasApiKey ? "已配置，留空保留" : "",
    fetchLabel: loading ? "获取中…" : "获取模型列表",
    busy: loading,
    note,
  };
}

export function paramsModel(state = {}, view) {
  const errors = fieldErrors(state, view.selected);
  const selected = effectiveSelection(view.selected, availability(state));
  const fields = fieldModel({ ...view, selected }).map((field) => ({ ...field, error: errors[field.name] || "" }));
  const orphans = Object.entries(errors)
    .filter(([name]) => !FIELD_NAMES.has(name))
    .map(([field, reason]) => ({ field, reason }));
  const cards = [{ id: "main", title: "主程序", fields: fields.filter((field) => field.card === "main") }];
  if (selected.includes("main")) {
    cards.push(modelCard(state, view, fields.filter((field) => field.card === "model")));
  }
  cards.push({ id: "voice", title: "语音", fields: fields.filter((field) => field.card === "voice") });
  return {
    cards,
    orphans,
    hint: "提示：局域网开放后接口无鉴权，仅建议在可信内网并配合防火墙白名单使用。",
  };
}

// Body for POST /api/model-config/detect, or null when this page view must
// not re-detect: no main component, no data directory yet, the user already
// edited a model field, or the server already restored a result (unless a new
// data directory explicitly forces it).
export function modelDetectRequest(state = {}, view = {}, options = {}) {
  if (!view || view.screen !== "params") return null;
  const selected = effectiveSelection(view.selected || [], availability(state));
  if (!selected.includes("main")) return null;
  if (view.modelTouched) return null;
  const info = view.model || {};
  if (!options.force && info.status && info.status !== "idle") return null;
  const dataDir = String((view.values && view.values.data_dir) || "").trim();
  if (!dataDir.startsWith("/")) return null;
  return { data_dir: dataDir };
}

// Apply a detect response: fill the URL and model only while the user has not
// typed a model field, and always record the list, status and provenance.
export function applyModelDetection(view = {}, data = {}) {
  const raw = data && typeof data === "object" ? data : {};
  const models = Array.isArray(raw.models) ? raw.models.map(String) : [];
  const selected = String(raw.selected || models[0] || "");
  const status = String(raw.status || (raw.found ? "ok" : "not_found"));
  const values = { ...(view.values || {}) };
  if (!view.modelTouched) {
    const apiBase = String(raw.api_base || "");
    if (apiBase) values.model_api_base = apiBase;
    const model = selected || String(raw.model || "");
    if (model) values.model_id = model;
  }
  return {
    values,
    model: {
      ...(view.model || {}),
      status,
      message: String(raw.message || ""),
      models,
      selected,
      provider: String(raw.provider || ""),
      preset: String(raw.preset || ""),
      model: String(raw.model || ""),
      apiBase: String(raw.api_base || (view.model && view.model.apiBase) || ""),
      source: String(raw.source || ""),
      hasApiKey: Boolean(raw.has_api_key || (view.model && view.model.hasApiKey)),
      loading: false,
    },
  };
}

// Apply a fetch response: success replaces the selected model with the
// server's pick, failure clears the list so the card falls back to manual
// entry while keeping whatever the user already typed.
export function applyModelFetch(view = {}, data = {}, options = {}) {
  const raw = data && typeof data === "object" ? data : {};
  const models = Array.isArray(raw.models) ? raw.models.map(String) : [];
  const selected = String(raw.selected || "");
  const status = String(raw.status || "error");
  const values = { ...(view.values || {}) };
  if (status === "ok" && selected) values.model_id = selected;
  return {
    values,
    model: {
      ...(view.model || {}),
      status,
      message: String(raw.message || ""),
      models: status === "ok" ? models : [],
      selected: status === "ok" ? selected : "",
      hasApiKey: Boolean(options.hasApiKey || (view.model && view.model.hasApiKey)),
      loading: false,
    },
  };
}

function ttsHostText(value) {
  if (value === "0.0.0.0") return "TTS 开放";
  if (value === "127.0.0.1") return "TTS 仅本机";
  return "TTS 默认";
}

function residentText(value) {
  if (value === "pm2") return "PM2（隔离）";
  if (value === "manual") return "手工";
  return "默认";
}

// One row either way: provider/model plus the URL when known, or the explicit
// "not configured" wording the summary and confirm page both show.
function modelFact(state = {}, view = {}) {
  const info = viewModelInfo(state, view);
  const values = view.values || {};
  const provider = String(info.provider || "");
  const model = String(values.model_id || info.selected || info.model || "");
  const apiBase = String(values.model_api_base || info.apiBase || "");
  if (!provider && !model) return { label: "模型", value: UNCONFIGURED_MODEL };
  const name = [provider, model].filter(Boolean).join(" / ");
  return { label: "模型", value: apiBase ? `${name} · ${apiBase}` : name, mono: true };
}

// All facts the wizard knows how to show; the aside and the confirm card pick
// different subsets. Ports follow the prototype: only filled values are
// listed, and a component contributes ports only while it is selected.
export function facts(state = {}, view) {
  const available = availability(state);
  const selected = effectiveSelection(view.selected, available);
  const values = effectiveValues(state, view.values);
  const ports = [];
  if (selected.includes("main")) ports.push(values.gw_port, values.ws_port);
  if (selected.includes("tts")) ports.push(values.tts_port);
  if (selected.includes("asr")) ports.push(values.asr_port);
  const portText = ports.filter(Boolean).join(" / ") || "默认";
  const lanParts = [];
  if (selected.includes("tts")) lanParts.push(ttsHostText(values.tts_host));
  lanParts.push(values.lan_mode === "on" ? "网关开放" : values.lan_mode === "off" ? "网关关闭并还原" : "网关保持现状");
  const rows = [
    {
      label: "组件",
      value: selected.length ? selected.map((id) => COMPONENT_SHORT[id]).join("、") : "未选择",
    },
    { label: "安装目录", value: values.prefix || "默认", mono: true },
    { label: "数据目录", value: values.data_dir || "默认", mono: true },
  ];
  if (selected.includes("main")) rows.push(modelFact(state, view));
  rows.push(
    { label: "端口", value: portText, mono: true },
    { label: "常驻", value: residentText(values.resident_mode) },
    { label: "局域网", value: lanParts.join(" · ") },
  );
  return rows;
}

export function summaryModel(state = {}, view) {
  if (isUninstallMode(state)) return uninstallAsideModel(state, view);
  return {
    rows: facts(state, view).filter((row) => row.label !== "数据目录"),
    note: SUMMARY_NOTE,
  };
}

export function confirmModel(state = {}, view) {
  return {
    rows: facts(state, view).map((row, index) => ({ ...row, index: String(index + 1) })),
    note: CONFIRM_NOTE,
  };
}

export function canContinue(screen, state = {}, view) {
  if (view.pending) return false;
  if (isUninstallMode(state)) {
    if (screen === "detect") return uninstallInstalled(state).length > 0;
    if (screen === "select") return effectiveUninstallSelection(state, view).length > 0;
    if (screen === "options") {
      if (!effectiveUninstallSelection(state, view).length) return false;
      if (view.purge_data && !view.data_confirm) return false;
      return true;
    }
    return false;
  }
  if (screen === "select") {
    return effectiveSelection(view.selected, availability(state)).length > 0;
  }
  if (screen === "params") {
    return Boolean(view.validated) && Object.keys(fieldErrors(state, view.selected)).length === 0;
  }
  if (screen === "detect") return true;
  return false;
}

export function nextScreen(screen) {
  const index = PRE_TASK_SCREENS.indexOf(screen);
  return index >= 0 && index < PRE_TASK_SCREENS.length - 1 ? PRE_TASK_SCREENS[index + 1] : null;
}

export function canStart(state = {}, view) {
  if (!view || view.screen !== "summary") return false;
  if (state.task) return false;
  if (view.pending) return false;
  if (isUninstallMode(state)) {
    if (!effectiveUninstallSelection(state, view).length) return false;
    if (view.purge_data && !view.data_confirm) return false;
    return true;
  }
  if (view.pending || !view.validated) return false;
  if (!effectiveSelection(view.selected, availability(state)).length) return false;
  return Object.keys(fieldErrors(state, view.selected)).length === 0;
}

// JSON body for /api/validate: every active field plus the effective
// component list. Empty values are omitted so the driver's own defaults for
// this host apply instead of a value the browser invented.
export function formPayload(state = {}, view) {
  const payload = {};
  const selected = effectiveSelection(view.selected, availability(state));
  for (const name of activeFields(selected)) {
    const value = view.values[name];
    if (value != null && value !== "") payload[name] = value;
  }
  const components = serializeComponents(selected);
  if (components) payload.components = components;
  return payload;
}

// ---------------------------------------------------------------- uninstall models

function uninstallDetected(state = {}) {
  const map = {};
  for (const entry of (state.detect && state.detect.components) || []) {
    if (!UNINSTALL_COMPONENTS[entry.id]) continue;
    map[entry.id] = { ok: Boolean(entry.ok), reason: String(entry.reason || "") };
  }
  return map;
}

export function uninstallInstalled(state = {}) {
  const detected = uninstallDetected(state);
  return UNINSTALL_COMPONENT_ORDER.filter((id) => detected[id] && detected[id].ok);
}

export function uninstallTargets(state = {}) {
  const raw = (state.uninstall && state.uninstall.targets) || {};
  const pm2 = raw.pm2 || {};
  const units = raw.units || {};
  return {
    prefix: String(raw.prefix || ""),
    data_dir: String(raw.data_dir || ""),
    tts_dir: String(raw.tts_dir || ""),
    stt_dir: String(raw.stt_dir || ""),
    asr_dir: String(raw.asr_dir || ""),
    container: String(raw.container || ""),
    pm2: { gateway: String(pm2.gateway || ""), tts: String(pm2.tts || ""), stt: String(pm2.stt || "") },
    units: { gateway: String(units.gateway || ""), tts: String(units.tts || ""), stt: String(units.stt || "") },
  };
}

export function parseUninstallComponents(text) {
  const picked = String(text || "")
    .split(",")
    .map((part) => part.trim());
  return UNINSTALL_COMPONENT_ORDER.filter((id) => picked.includes(id));
}

export function serializeUninstallComponents(selected) {
  return UNINSTALL_COMPONENT_ORDER.filter((id) => selected.includes(id)).join(",");
}

export function initialUninstallView(state = {}) {
  const form = (state.uninstall && state.uninstall.form) || {};
  const installed = uninstallInstalled(state);
  const selected =
    typeof form.components === "string"
      ? parseUninstallComponents(form.components).filter((id) => installed.includes(id))
      : installed.slice();
  return {
    screen: screenOf(state),
    selected,
    purge: Boolean(form.purge),
    purge_data: Boolean(form.purge_data),
    data_confirm: Boolean(form.data_confirm),
    values: {},
    pending: null,
    validated: true,
  };
}

export function needsDetect(state = {}) {
  if (isUninstallMode(state)) return !((state.detect && state.detect.components) || []).length;
  return detectModel(state).empty;
}

export function uninstallDetectModel(state = {}) {
  const detected = uninstallDetected(state);
  const targets = uninstallTargets(state);
  const rows = UNINSTALL_COMPONENT_ORDER.map((id) => {
    const info = detected[id];
    const installed = Boolean(info && info.ok);
    let value;
    if (!installed) {
      value = id === "asr" ? "未检测到容器或目录" : "未检测到 PM2 应用、单元或目录";
    } else if (id === "asr") {
      value = `容器 ${targets.container} · ${targets.asr_dir}`;
    } else if (id === "gateway") {
      value = `PM2 应用 ${targets.pm2.gateway} · systemd ${targets.units.gateway}`;
    } else {
      value = `PM2 应用 ${targets.pm2[id]} · ${id === "tts" ? targets.tts_dir : targets.stt_dir}`;
    }
    return {
      id,
      label: UNINSTALL_COMPONENTS[id].title,
      value,
      installed,
      pill: installed ? { tone: "ok", text: "已安装" } : { tone: "plain", text: "未检测到" },
    };
  });
  const installed = rows.filter((row) => row.installed).map((row) => row.id);
  return { rows, installed, empty: installed.length === 0 };
}

export function uninstallChoiceModel(state = {}, selected = []) {
  const detected = uninstallDetected(state);
  return UNINSTALL_COMPONENT_ORDER.map((id) => {
    const info = detected[id];
    const installed = Boolean(info && info.ok);
    return {
      id,
      title: UNINSTALL_COMPONENTS[id].title,
      desc: UNINSTALL_COMPONENTS[id].desc,
      checked: installed && selected.includes(id),
      disabled: !installed,
      reason: installed ? "" : "未检测到该组件",
      tag: installed ? { tone: "ok", text: "已安装" } : { tone: "plain", text: "未安装" },
    };
  });
}

function effectiveUninstallSelection(state, view) {
  const installed = uninstallInstalled(state);
  return UNINSTALL_COMPONENT_ORDER.filter((id) => installed.includes(id) && (view.selected || []).includes(id));
}

function isNestedPath(child, parent) {
  const base = String(parent || "").replace(/\/+$/, "");
  if (!base || !child) return false;
  return String(child).startsWith(base + "/");
}

export function uninstallFormPayload(view = {}) {
  return {
    components: serializeUninstallComponents(view.selected || []),
    purge: Boolean(view.purge),
    purge_data: Boolean(view.purge_data),
    data_confirm: Boolean(view.data_confirm),
  };
}

export function uninstallProgramDirs(state = {}, view = {}) {
  const targets = uninstallTargets(state);
  const selected = effectiveUninstallSelection(state, view);
  const purgeData = Boolean(view.purge_data && view.data_confirm);
  const dirs = [];
  if (selected.includes("gateway") && !(isNestedPath(targets.data_dir, targets.prefix) && !purgeData)) {
    dirs.push(targets.prefix);
  }
  if (selected.includes("tts")) dirs.push(targets.tts_dir);
  if (selected.includes("stt")) dirs.push(targets.stt_dir);
  if (selected.includes("asr")) dirs.push(targets.asr_dir);
  return dirs.filter(Boolean);
}

export function uninstallOptionsModel(state = {}, view = {}) {
  const targets = uninstallTargets(state);
  const dirs = uninstallProgramDirs(state, view);
  const purgeData = Boolean(view.purge_data);
  return {
    purge: Boolean(view.purge || purgeData),
    purgeData,
    dataConfirm: Boolean(view.data_confirm),
    dataPath: targets.data_dir,
    dirs,
    dirsText: dirs.length ? dirs.join("、") : "无",
    hint: "同名但不属于本栈的 PM2 应用会被拒绝并保留。",
  };
}

export function uninstallSummaryModel(state = {}, view = {}) {
  const targets = uninstallTargets(state);
  const selected = effectiveUninstallSelection(state, view);
  const purgeData = Boolean(view.purge_data && view.data_confirm);
  const purge = Boolean(view.purge || purgeData);
  const rows = [];
  const apps = selected
    .filter((id) => id !== "asr")
    .map((id) => targets.pm2[id])
    .filter(Boolean);
  const units = selected
    .filter((id) => id !== "asr")
    .map((id) => targets.units[id])
    .filter(Boolean);
  if (apps.length) rows.push({ label: "停止并移除 PM2 应用", value: apps.join("、"), mono: true });
  if (units.length) rows.push({ label: "移除 systemd 单元", value: units.join("、"), mono: true });
  if (selected.includes("asr")) {
    rows.push({ label: "删除 ASR 容器", value: `${targets.container}（保留镜像）`, mono: true });
  }
  const dirs = uninstallProgramDirs(state, view);
  if (purge && dirs.length) rows.push({ label: "删除程序目录", value: dirs.join("、"), mono: true });
  if (purgeData) rows.push({ label: "删除数据目录", value: `${targets.data_dir}（已二次确认）`, mono: true });
  let note = "影响范围：只操作本栈应用；不会改动其他 PM2 应用与 dump.pm2。";
  if (purge && selected.includes("gateway") && isNestedPath(targets.data_dir, targets.prefix) && !purgeData) {
    note += ` 数据目录位于安装目录内（${targets.data_dir}），未选择删除数据，安装目录 ${targets.prefix} 保留。`;
  }
  return { rows: rows.map((row, index) => ({ ...row, index: String(index + 1) })), note, apps, units, dirs };
}

export function uninstallAsideModel(state = {}, view = {}) {
  const selected = effectiveUninstallSelection(state, view);
  return {
    rows: [
      {
        label: "组件",
        value: selected.length ? selected.map((id) => UNINSTALL_SHORT[id]).join("、") : "未选择",
      },
      { label: "程序文件", value: view.purge || view.purge_data ? "删除" : "保留" },
      { label: "数据目录", value: view.purge_data ? "删除" : "保留" },
      { label: "影响范围", value: "仅本栈应用" },
    ],
    note: "不会改动其他 PM2 应用与 dump.pm2。",
  };
}

const UNINSTALL_RESULT_PILLS = {
  deleted: { tone: "ok", text: "已删除" },
  kept: { tone: "plain", text: "保留" },
  failed: { tone: "err", text: "失败" },
};

function uninstallSelectionFromState(state = {}) {
  const installed = uninstallInstalled(state);
  const form = (state.uninstall && state.uninstall.form) || {};
  if (typeof form.components !== "string") return installed;
  const chosen = parseUninstallComponents(form.components);
  return installed.filter((id) => chosen.includes(id));
}

export function uninstallResultModel(state = {}) {
  const task = state.task || {};
  const result = task.result || null;
  const status = String(task.status || "failed");
  const exitRaw = task.exit_code != null ? task.exit_code : result ? result.exit_code : null;
  const exitCode = exitRaw == null ? null : Number(exitRaw);
  const exitCodeText = exitCode === null || Number.isNaN(exitCode) ? "—" : String(exitCode);
  const steps = Array.isArray(task.steps) ? task.steps : [];
  const stepById = new Map(steps.map((step) => [String(step.id || ""), step]));
  const installed = uninstallInstalled(state);
  const selected = uninstallSelectionFromState(state);
  const rows = UNINSTALL_COMPONENT_ORDER.map((id) => {
    const step = stepById.get(`uninstall_${id}`) || null;
    let key;
    let detail;
    if (step) {
      const stepState = String(step.state || "");
      if (stepState === "done") {
        key = "deleted";
        detail = String(step.detail || "") || "已移除";
      } else if (stepState === "already_ready") {
        key = "kept";
        detail = "未安装";
      } else if (stepState === "failed" || stepState === "skipped" || stepState === "aborted") {
        key = "failed";
        detail = "执行失败，已保留，详见日志";
      } else {
        key = "kept";
        detail = "未执行，已保留";
      }
    } else if (installed.includes(id) && selected.includes(id)) {
      key = "kept";
      detail = "未执行，已保留";
    } else if (installed.includes(id)) {
      key = "kept";
      detail = "按选择保留";
    } else {
      key = "kept";
      detail = "未安装";
    }
    return { id, label: UNINSTALL_SHORT[id], value: detail, status: key, pill: UNINSTALL_RESULT_PILLS[key] };
  });
  const purgeStep = stepById.get("purge") || null;
  if (purgeStep) {
    let key = "kept";
    let detail = "未执行";
    if (purgeStep.state === "done") {
      key = "deleted";
      detail = "程序目录与数据目录已清理";
    } else if (["failed", "skipped", "aborted"].includes(String(purgeStep.state))) {
      key = "failed";
      detail = "清理失败，详见日志";
    }
    rows.push({ id: "purge", label: "程序与数据", value: detail, status: key, pill: UNINSTALL_RESULT_PILLS[key] });
  }
  const failedCount = rows.filter((row) => row.status === "failed").length;
  const deletedCount = rows.filter((row) => row.status === "deleted").length;
  const keptCount = rows.filter((row) => row.status === "kept").length;
  const succeeded = status === "succeeded" && (exitCode === null || exitCode === 0) && failedCount === 0;
  const title = failedCount > 0 ? `卸载完成（${failedCount} 项失败）` : succeeded ? "卸载完成" : "卸载失败";
  const lede =
    failedCount > 0
      ? `退出码 ${exitCodeText} · 失败项已保留，可查看日志后重试。`
      : succeeded
        ? `退出码 ${exitCodeText} · 已删除 ${deletedCount} 项，保留 ${keptCount} 项。`
        : `退出码 ${exitCodeText} · 存在失败或中止的步骤，请查看日志。`;
  return {
    present: Boolean(state.task),
    status,
    succeeded,
    title,
    lede,
    exitCode,
    exitCodeText,
    rows,
    steps: stepModels(steps),
    failed: result && Array.isArray(result.failed) ? result.failed.map(String) : [],
    kept: result && Array.isArray(result.kept) ? result.kept.map(String) : [],
  };
}

// ---------------------------------------------------------------- execution / result

export function formatDuration(ms) {
  const value = Math.max(0, Math.round(Number(ms) || 0));
  if (value === 0) return "0 秒";
  if (value < 10000) return `${(value / 1000).toFixed(1)} 秒`;
  if (value < 60000) return `${Math.round(value / 1000)} 秒`;
  const wholeSeconds = Math.round(value / 1000);
  const minutes = Math.floor(wholeSeconds / 60);
  const seconds = wholeSeconds % 60;
  if (minutes < 60) return `${minutes} 分 ${seconds} 秒`;
  const hours = Math.floor(minutes / 60);
  return `${hours} 小时 ${minutes % 60} 分`;
}

const STEP_PILLS = {
  pending: { tone: "plain", text: "等待" },
  running: { tone: "info", text: "进行中" },
  done: { tone: "ok", text: "✔ 成功" },
  already_ready: { tone: "plain", text: "已就绪跳过" },
  skipped: { tone: "warn", text: "失败后跳过" },
  failed: { tone: "err", text: "✘ 失败" },
  aborted: { tone: "err", text: "已中止" },
};

export function stepModels(steps = []) {
  return (Array.isArray(steps) ? steps : []).map((raw) => {
    const stateName = STEP_PILLS[raw.state] ? raw.state : "pending";
    const durationMs = Math.max(0, Number(raw.duration_ms) || 0);
    const terminal = stateName !== "pending" && stateName !== "running";
    const base =
      String(raw.detail || "") ||
      String(raw.title || "") ||
      (stateName === "pending" ? "等待上一步" : stateName === "running" ? "正在执行…" : stateName);
    const durationText = terminal ? formatDuration(durationMs) : "";
    const msg = terminal ? `${base} · 耗时 ${durationText}` : base;
    return {
      id: String(raw.id || ""),
      name: String(raw.id || ""),
      title: String(raw.title || raw.id || ""),
      detail: String(raw.detail || ""),
      state: stateName,
      duration_ms: durationMs,
      durationText,
      msg,
      pill: STEP_PILLS[stateName],
    };
  });
}

const FAILURE_ACTIONS = [
  { id: "retry", label: "重试该项" },
  { id: "skip", label: "跳过继续" },
  { id: "view-log", label: "查看日志" },
  { id: "abort", label: "中止" },
];

export function progressModel(state = {}) {
  const task = state.task || null;
  const percentRaw = task && task.progress ? Number(task.progress.percent) : 0;
  const percent = Math.max(0, Math.min(100, Math.round(Number.isFinite(percentRaw) ? percentRaw : 0)));
  const elapsed = task ? Number(task.elapsed_ms) || 0 : 0;
  const steps = stepModels(task && task.steps ? task.steps : []);
  const status = task ? String(task.status || "running") : "running";
  const awaiting = status === "awaiting";
  const failedStep =
    (task && task.failed_step) || (steps.find((step) => step.state === "failed") || {}).id || "";
  const failure = awaiting
    ? {
        title: `步骤 ${failedStep || "未知"} 执行失败`,
        message: `请选择重试该项、跳过继续，或中止${isUninstallMode(state) ? "卸载" : "安装"}。`,
        actions: FAILURE_ACTIONS.slice(),
      }
    : null;
  return {
    present: Boolean(task),
    status,
    running: status === "running",
    awaiting,
    finished: status === "succeeded" || status === "failed",
    succeeded: status === "succeeded",
    percent,
    percentText: `${percent}%`,
    elapsed_ms: elapsed,
    elapsedText: formatDuration(elapsed),
    hint: `${percent}% · 已用时 ${formatDuration(elapsed)}`,
    steps,
    failedStep,
    failure,
    exitCode: task ? task.exit_code : null,
  };
}

const ADDRESS_LABELS = [
  ["gateway", "网关 / WebUI"],
  ["health", "网关健康"],
  ["tts", "TTS"],
  ["asr", "ASR"],
];

const EXTENSION_LABELS = [
  ["gateway", "网关地址"],
  ["tts", "语音合成地址"],
  ["client_id", "客户端标识"],
];

// Driver result.model (ticket 04's v1 field): what the model step wrote, or
// the explicit "not configured" note when the install skipped it.
function modelResultModel(result) {
  const raw = result && result.model ? result.model : null;
  const configured = Boolean(raw && raw.configured);
  const provider = String((raw && raw.provider) || "");
  const preset = String((raw && raw.preset) || "");
  const model = String((raw && raw.model) || "");
  const apiBase = String((raw && raw.api_base) || "");
  const configPath = String((raw && raw.config_path) || "");
  const rows = configured
    ? [
        { key: "provider", label: "provider", value: provider || "—" },
        { key: "model", label: "model", value: model || "—" },
        { key: "api_base", label: "URL", value: apiBase || "—" },
        { key: "config_path", label: "配置文件", value: configPath || "—" },
      ]
    : [];
  return {
    present: Boolean(raw),
    configured,
    provider,
    preset,
    model,
    apiBase,
    configPath,
    rows,
    text: configured ? [provider, model].filter(Boolean).join(" / ") || "已配置" : "未配置模型",
    pill: configured ? { tone: "ok", text: "已配置" } : { tone: "warn", text: "⚠ 未配置模型" },
  };
}

export function resultModel(state = {}) {
  if (isUninstallMode(state)) return uninstallResultModel(state);
  const task = state.task || {};
  const result = task.result || null;
  const status = String(task.status || "failed");
  const exitRaw = task.exit_code != null ? task.exit_code : result ? result.exit_code : null;
  const exitCode = exitRaw == null ? null : Number(exitRaw);
  const succeeded = status === "succeeded" && (exitCode === null || exitCode === 0);
  const steps = stepModels(task.steps || []);
  const exitCodeText = exitCode === null || Number.isNaN(exitCode) ? "—" : String(exitCode);
  const addressesRaw = result && result.addresses ? result.addresses : {};
  const addresses = [];
  for (const [key, label] of ADDRESS_LABELS) {
    if (addressesRaw[key]) addresses.push({ key, label, value: String(addressesRaw[key]) });
  }
  const extensionRaw = result && result.extension_values ? result.extension_values : {};
  const extensionValues = EXTENSION_LABELS.map(([key, label]) => ({
    key,
    label,
    value: String(extensionRaw[key] == null ? "" : extensionRaw[key]),
  }));
  const failed = result && Array.isArray(result.failed) ? result.failed.map(String) : [];
  const kept = result && Array.isArray(result.kept) ? result.kept.map(String) : [];
  return {
    present: Boolean(state.task),
    status,
    succeeded,
    hasResult: Boolean(result),
    title: succeeded ? "安装完成" : "安装失败",
    lede: succeeded
      ? `退出码 ${exitCodeText} · 全部 ${steps.length} 个步骤成功。`
      : `退出码 ${exitCodeText} · 存在失败或中止的步骤，请查看日志。`,
    exitCode,
    exitCodeText,
    steps,
    addresses,
    extensionValues,
    transcriptJson: result ? String(result.transcript_json || "") : "",
    failed,
    kept,
    model: modelResultModel(result),
  };
}

export function logLineTone(line) {
  const text = String(line == null ? "" : line).trim();
  if (text.startsWith("==>") || text.startsWith("执行：")) return "run";
  if (text.startsWith("✔") || text.startsWith("完成：") || text.startsWith("已就绪：")) return "ok";
  if (text.startsWith("✘") || text.startsWith("失败：") || text.includes("协议错误")) return "err";
  return "";
}

export function logLinesModel(lines = []) {
  return (Array.isArray(lines) ? lines : []).map((line) => {
    const text = String(line == null ? "" : line);
    return { text, tone: logLineTone(text) };
  });
}
