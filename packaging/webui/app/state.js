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

// Screens this ticket renders; progress/result arrive with the install task.
export const ACTIVE_SCREENS = ["detect", "select", "params", "summary"];

// Component order and the copy the prototype shows. The availability itself
// always comes from the driver's detect events, never from this table.
export const COMPONENT_ORDER = ["main", "extras", "tts", "asr"];

export const COMPONENTS = {
  main: { title: "耘智管家主程序", desc: "网关、WebUI、扩展对接 · 已安装将复用/升级" },
  extras: { title: "extras", desc: "内部 skill / CLI App / MCP · 约 6 MB" },
  tts: { title: "TTS 语音合成", desc: "Qwen3-TTS 1.7B · GPU1 · 约 13 GB 磁盘" },
  asr: { title: "ASR 语音识别", desc: "Qwen3-ASR-0.6B · vLLM · GPU1" },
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
      { value: "", label: "默认（保持现状）" },
      { value: "on", label: "开放" },
      { value: "off", label: "关闭并还原" },
    ],
  },
];

const FIELD_NAMES = new Set(FIELDS.map((field) => field.name));

const FIELDS_BY_COMPONENT = {
  main: ["data_dir", "gw_port", "ws_port"],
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

export function screenOf(state = {}) {
  return ACTIVE_SCREENS.includes(state.screen) ? state.screen : "detect";
}

export function stepsModel(screen) {
  return STEPS.map((step) => ({
    id: step.id,
    label: step.label,
    on: step.id === screen,
    disabled: !ACTIVE_SCREENS.includes(step.id),
  }));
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

export function initialView(state = {}) {
  const form = state.form || {};
  const values = {};
  for (const field of FIELDS) {
    const value = form[field.name];
    if (typeof value === "string" || typeof value === "number") values[field.name] = String(value);
  }
  return {
    screen: screenOf(state),
    selected: form.components ? parseComponents(form.components) : DEFAULT_SELECTION.slice(),
    values,
    pending: null,
    validated: Object.keys(state.validation || {}).length > 0,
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
    options: field.options || [],
    value: view.values[field.name] || "",
    disabled: Boolean(field.needs && !view.selected.includes(field.needs)),
  }));
}

export function paramsModel(state = {}, view) {
  const errors = fieldErrors(state, view.selected);
  const selected = effectiveSelection(view.selected, availability(state));
  const fields = fieldModel({ ...view, selected }).map((field) => ({ ...field, error: errors[field.name] || "" }));
  const orphans = Object.entries(errors)
    .filter(([name]) => !FIELD_NAMES.has(name))
    .map(([field, reason]) => ({ field, reason }));
  return {
    cards: [
      { id: "main", title: "主程序", fields: fields.filter((field) => field.card === "main") },
      { id: "voice", title: "语音", fields: fields.filter((field) => field.card === "voice") },
    ],
    orphans,
    hint: "提示：局域网开放后接口无鉴权，仅建议在可信内网并配合防火墙白名单使用。",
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

// All facts the wizard knows how to show; the aside and the confirm card pick
// different subsets. Ports follow the prototype: only filled values are
// listed, and a component contributes ports only while it is selected.
export function facts(state = {}, view) {
  const available = availability(state);
  const selected = effectiveSelection(view.selected, available);
  const values = view.values;
  const ports = [];
  if (selected.includes("main")) ports.push(values.gw_port, values.ws_port);
  if (selected.includes("tts")) ports.push(values.tts_port);
  if (selected.includes("asr")) ports.push(values.asr_port);
  const portText = ports.filter(Boolean).join(" / ") || "默认";
  const lanParts = [];
  if (selected.includes("tts")) lanParts.push(ttsHostText(values.tts_host));
  lanParts.push(values.lan_mode === "on" ? "网关开放" : values.lan_mode === "off" ? "网关关闭并还原" : "网关保持现状");
  return [
    {
      label: "组件",
      value: selected.length ? selected.map((id) => COMPONENT_SHORT[id]).join("、") : "未选择",
    },
    { label: "安装目录", value: values.prefix || "默认", mono: true },
    { label: "数据目录", value: values.data_dir || "默认", mono: true },
    { label: "端口", value: portText, mono: true },
    { label: "常驻", value: residentText(values.resident_mode) },
    { label: "局域网", value: lanParts.join(" · ") },
  ];
}

export function summaryModel(state = {}, view) {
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
  const index = ACTIVE_SCREENS.indexOf(screen);
  return index >= 0 && index < ACTIVE_SCREENS.length - 1 ? ACTIVE_SCREENS[index + 1] : null;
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
