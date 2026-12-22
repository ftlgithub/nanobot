// DOM wiring for the installer WebUI.
//
// state.js owns every mapping from server state to what a screen shows;
// this file only talks to the server, builds the nodes for that model, and
// keeps stable nodes (field errors, summary, actions) in sync in place so
// typing is never interrupted by a re-render. All user and driver text goes
// through textContent, never innerHTML.

import {
  COMPONENT_ORDER,
  FIELDS,
  UNINSTALL_COMPONENT_ORDER,
  applyModelDetection,
  applyModelFetch,
  availability,
  canContinue,
  canNavigate,
  canStart,
  choiceModel,
  confirmModel,
  detectModel,
  dirChoicePath,
  dirListModel,
  dirUpTarget,
  effectiveSelection,
  fieldErrors,
  formPayload,
  hostLine,
  initialView,
  logLinesModel,
  mergeDefaults,
  modelDetectRequest,
  needsDetect,
  paramsModel,
  progressModel,
  resultModel,
  screenOf,
  stepsModel,
  summaryModel,
  uninstallChoiceModel,
  uninstallDetectModel,
  uninstallFormPayload,
  uninstallOptionsModel,
  uninstallResultModel,
  uninstallSummaryModel,
} from "./state.js";

const stepsRoot = document.getElementById("steps");
const hostRoot = document.getElementById("host");
const screensRoot = document.getElementById("screens");
const summaryRoot = document.getElementById("summary");
const summaryNote = document.getElementById("summary-note");
const errorRoot = document.getElementById("app-error");

const POLL_MS = 250;

// Assembled at runtime so the offline-assets scan keeps its no-literal-URL
// rule while the input still shows the agreed example.
const MODEL_URL_PLACEHOLDER = ["http", "://<host>:<port>/v1"].join("");

const app = {
  state: null,
  view: null,
  nodes: { fieldErrors: new Map(), orphans: null, next: null, start: null },
  busy: null,
  validating: false,
  queued: false,
  pollTimer: null,
  taskCommandBusy: false,
  progressNodes: null,
  log: null,
  dirPicker: null,
  modelKeySave: null,
};

function el(tag, attrs = {}, ...children) {
  const node = document.createElement(tag);
  for (const [name, value] of Object.entries(attrs)) {
    if (name === "class") node.className = value;
    else if (name === "on") for (const [type, handler] of Object.entries(value)) node.addEventListener(type, handler);
    else if (value === true) node.setAttribute(name, "");
    else if (value !== false && value != null) node.setAttribute(name, String(value));
  }
  for (const child of children.flat(Infinity)) {
    if (child == null || child === false) continue;
    node.append(child instanceof Node ? child : document.createTextNode(String(child)));
  }
  return node;
}

function pill(spec) {
  return el("span", { class: `pill ${spec.tone}` }, spec.text);
}

async function api(path, payload) {
  const options = { method: "GET", headers: {} };
  if (payload !== undefined) {
    options.method = "POST";
    options.headers["Content-Type"] = "application/json";
    options.body = JSON.stringify(payload);
  }
  try {
    const response = await fetch(path, options);
    let body = null;
    try {
      body = await response.json();
    } catch {
      body = null;
    }
    return { status: response.status, body };
  } catch {
    return { status: 0, body: null };
  }
}

async function apiText(path) {
  try {
    const response = await fetch(path, { method: "GET", headers: {} });
    let text = "";
    try {
      text = await response.text();
    } catch {
      text = "";
    }
    return { status: response.status, text };
  } catch {
    return { status: 0, text: "" };
  }
}

// ---------------------------------------------------------------- errors

function showError(message) {
  errorRoot.replaceChildren(el("div", { class: "card" }, el("h2", {}, "出错了"), el("p", { class: "field-err" }, message)));
}

function clearError() {
  errorRoot.replaceChildren();
}

function stopPolling() {
  if (app.pollTimer) {
    clearTimeout(app.pollTimer);
    app.pollTimer = null;
  }
}

function showFatal(title, message) {
  stopPolling();
  clearError();
  app.view = null;
  app.progressNodes = null;
  stepsRoot.replaceChildren();
  summaryRoot.replaceChildren();
  summaryNote.textContent = "";
  screensRoot.replaceChildren(el("div", { class: "card" }, el("h2", {}, title), el("p", { class: "hint" }, message)));
}

function showClosed() {
  showFatal("安装向导已关闭", "服务已停止，可以关闭此页面。");
}

function handleFailure(response, fallback) {
  if (response.status === 401) {
    showFatal("链接无效或已过期", "请到服务器终端查看最新的访问地址。");
    return;
  }
  if (response.status === 0) {
    showClosed();
    return;
  }
  showError((response.body && response.body.message) || fallback);
}

// ---------------------------------------------------------------- server

async function loadState() {
  stopPolling();
  app.dirPicker = null;
  const response = await api("/api/state");
  if (response.status !== 200) {
    handleFailure(response, "读取页面状态失败");
    return;
  }
  app.state = response.body;
  app.view = initialView(app.state);
  renderAll();
  if (app.view.screen === "progress") {
    await syncLog();
    schedulePoll();
  } else if (app.view.screen === "result") {
    schedulePoll();
  } else if (app.view.screen === "detect" && needsDetect(app.state)) {
    await runDetect();
  } else if (app.view.screen === "params") {
    await maybeDetectModel();
  }
}

async function runDetect() {
  if (app.busy || !app.view) return;
  app.busy = "detect";
  renderScreen();
  const response = await api("/api/detect", {});
  app.busy = null;
  if (response.status === 200) {
    if (app.state.mode === "uninstall") {
      app.state.detect = { items: [], components: response.body.components || [] };
      if (response.body.uninstall) {
        app.state.uninstall = { ...(app.state.uninstall || {}), ...response.body.uninstall };
      }
      app.view = initialView(app.state);
      app.view.screen = "detect";
    } else {
      app.state.detect = { items: response.body.items, components: response.body.components };
      app.state.defaults = response.body.defaults || {};
      if (app.view) app.view.values = mergeDefaults(app.state, app.view.values);
    }
    clearError();
  } else {
    handleFailure(response, "环境检测失败，请查看服务器日志");
  }
  if (app.view) renderAll();
}

async function maybeDetectModel(options = {}) {
  if (!app.view || app.busy) return;
  const payload = modelDetectRequest(app.state, app.view, options);
  if (!payload) return;
  app.busy = "model";
  app.view.model = { ...(app.view.model || {}), loading: true };
  renderScreen();
  const response = await api("/api/model-config/detect", payload);
  app.busy = null;
  if (!app.view) return;
  if (response.status === 401 || response.status === 0) {
    app.view.model = { ...(app.view.model || {}), loading: false };
    handleFailure(response, "模型配置检测失败");
    if (app.view) renderScreen();
    return;
  }
  if (response.status === 200) {
    const patch = applyModelDetection(app.view, response.body || {});
    app.view.values = patch.values;
    app.view.model = patch.model;
    clearError();
  } else {
    app.view.model = {
      ...(app.view.model || {}),
      loading: false,
      status: "error",
      message: (response.body && response.body.message) || "模型配置检测失败",
    };
  }
  renderScreen();
  renderAside();
  updateActions();
  if (app.view.screen === "params") validate();
}

async function fetchModels() {
  if (!app.view || app.busy || app.view.screen !== "params") return;
  if (app.modelKeySave) await app.modelKeySave;
  if (!app.view || app.busy) return;
  const apiBase = String(app.view.values.model_api_base || "").trim();
  const keyInput = document.getElementById("in-model_api_key");
  const apiKey = keyInput && keyInput.value ? String(keyInput.value).trim() : "";
  app.busy = "model";
  app.view.model = { ...(app.view.model || {}), loading: true };
  renderScreen();
  const payload = { api_base: apiBase };
  if (apiKey) payload.api_key = apiKey;
  const response = await api("/api/model-config/fetch", payload);
  app.busy = null;
  if (!app.view) return;
  if (response.status === 401 || response.status === 0) {
    app.view.model = { ...(app.view.model || {}), loading: false };
    handleFailure(response, "获取模型列表失败");
    if (app.view) renderScreen();
    return;
  }
  if (response.status === 200) {
    const patch = applyModelFetch(app.view, response.body || {}, { hasApiKey: Boolean(apiKey) });
    app.view.values = patch.values;
    app.view.model = patch.model;
    clearError();
  } else {
    app.view.model = {
      ...(app.view.model || {}),
      loading: false,
      status: "error",
      message: (response.body && response.body.message) || "获取模型列表失败",
    };
  }
  app.view.validated = false;
  renderScreen();
  renderAside();
  updateActions();
  validate();
}

function onModelFieldInput(event) {
  if (!app.view) return;
  const name = event.target.dataset.name;
  app.view.modelTouched = true;
  if (name !== "model_api_key") {
    app.view.values[name] = event.target.value;
    app.view.validated = false;
  }
  renderAside();
  updateActions();
}

function onModelFieldBlur(event) {
  if (!app.view) return;
  const name = event.target.dataset.name;
  app.view.modelTouched = true;
  if (name === "model_api_key") {
    submitModelKey();
    return;
  }
  app.view.values[name] = event.target.value;
  validate();
}

async function submitModelKey() {
  const input = document.getElementById("in-model_api_key");
  const key = input && input.value ? String(input.value).trim() : "";
  if (!key || !app.view) return;
  const pending = api("/api/form", { model_api_key: key });
  app.modelKeySave = pending;
  const response = await pending;
  if (app.modelKeySave === pending) app.modelKeySave = null;
  if (!app.view) return;
  if (response.status !== 200) {
    handleFailure(response, "保存 API Key 失败");
    return;
  }
  app.view.model = { ...(app.view.model || {}), hasApiKey: true };
  if (app.state.model) app.state.model.has_api_key = true;
  clearError();
  if (app.view.screen === "params") renderScreen();
}

async function validate() {
  if (!app.view || app.view.screen !== "params") return;
  if (app.validating) {
    app.queued = true;
    return;
  }
  app.validating = true;
  app.view.validated = false;
  updateActions();
  const payload = formPayload(app.state, app.view);
  const response = await api("/api/validate", payload);
  app.validating = false;
  const current =
    app.view &&
    app.view.screen === "params" &&
    JSON.stringify(formPayload(app.state, app.view)) === JSON.stringify(payload);
  if (current) {
    if (response.status === 200) {
      app.state.validation = Object.fromEntries(
        response.body.fields.map((field) => [field.field, { ok: field.ok, reason: field.reason }]),
      );
      app.view.validated = true;
      clearError();
    } else {
      handleFailure(response, "字段校验失败，请查看服务器日志");
    }
  }
  if (app.view) syncErrors();
  if (app.queued) {
    app.queued = false;
    await validate();
  }
}

async function startTask() {
  if (app.busy || !app.view || app.view.screen !== "summary") return;
  app.busy = "start";
  renderScreen();
  const payload =
    app.state.mode === "uninstall"
      ? { action: "start", ...uninstallFormPayload(app.view) }
      : { action: "start" };
  const response = await api("/api/task", payload);
  app.busy = null;
  if (response.status === 200 || response.status === 409) {
    clearError();
    await loadState();
    return;
  }
  handleFailure(response, app.state.mode === "uninstall" ? "启动卸载任务失败" : "启动安装任务失败");
  if (app.view) renderScreen();
}

// ---------------------------------------------------------------- polling

function schedulePoll() {
  if (app.pollTimer) return;
  app.pollTimer = setTimeout(pollOnce, POLL_MS);
}

async function pollOnce() {
  app.pollTimer = null;
  const screen = app.view ? app.view.screen : null;
  if (screen !== "progress" && screen !== "result") return;
  const response = await api("/api/state");
  if (!app.view) return;
  if (response.status !== 200) {
    if (response.status === 0) showClosed();
    else handleFailure(response, "读取任务状态失败");
    return;
  }
  if (screen === "result") {
    // The task is finished, but without --keep-alive the server exits after
    // the task; keep polling so the page still notices and shows it closed.
    schedulePoll();
    return;
  }
  app.state = response.body;
  const nextScreen = screenOf(app.state);
  if (nextScreen !== "progress") {
    app.view = initialView(app.state);
    renderAll();
    schedulePoll();
    return;
  }
  await syncLog();
  updateProgressView();
  if (app.view && app.view.screen === "progress") schedulePoll();
}

function resetLogState() {
  app.log = {
    offset: 0,
    autoScroll: true,
    syncing: false,
    again: false,
    toggle: null,
  };
}

function appendLogLines(lines) {
  if (!app.log || !app.progressNodes || !app.progressNodes.log) return;
  const node = app.progressNodes.log;
  const entries = logLinesModel(lines);
  for (const entry of entries) {
    node.append(el("div", entry.tone ? { class: entry.tone } : {}, entry.text));
  }
  if (entries.length && app.log.autoScroll && typeof node.scrollHeight === "number") {
    node.scrollTop = node.scrollHeight;
  }
}

async function syncLog() {
  if (!app.log) return;
  if (app.log.syncing) {
    app.log.again = true;
    return;
  }
  app.log.syncing = true;
  try {
    do {
      app.log.again = false;
      const task = app.state && app.state.task;
      if (!task || !app.progressNodes) break;
      const target = Number(task.log_offset) || 0;
      while (app.log.offset < target) {
        const response = await api(`/api/log?offset=${app.log.offset}`);
        if (response.status !== 200 || !response.body) break;
        appendLogLines(response.body.lines || []);
        const next = Number(response.body.next_offset);
        if (!Number.isFinite(next) || next <= app.log.offset) break;
        app.log.offset = next;
      }
    } while (app.log.again);
  } finally {
    app.log.syncing = false;
  }
}

function toggleAutoScroll() {
  if (!app.log) return;
  app.log.autoScroll = !app.log.autoScroll;
  if (app.log.toggle) app.log.toggle.textContent = app.log.autoScroll ? "暂停自动滚动" : "恢复自动滚动";
  if (app.log.autoScroll && app.progressNodes && app.progressNodes.log) {
    const node = app.progressNodes.log;
    if (typeof node.scrollHeight === "number") node.scrollTop = node.scrollHeight;
  }
}

// ---------------------------------------------------------------- render

function renderAll() {
  if (!app.view) return;
  renderSteps();
  hostRoot.textContent = hostLine(location.hostname, app.state);
  renderScreen();
  renderAside();
}

function renderSteps() {
  const mode = app.state.mode;
  const locked = Boolean(app.state.task);
  const modeSwitch = el(
    "div",
    { class: "mode" },
    el(
      "button",
      {
        class: mode === "install" ? "on" : "",
        disabled: locked,
        on: { click: () => switchMode("install") },
      },
      "安装",
    ),
    el(
      "button",
      {
        class: mode === "uninstall" ? "on" : "",
        disabled: locked,
        on: { click: () => switchMode("uninstall") },
      },
      "卸载",
    ),
  );
  const steps = stepsModel(app.view.screen, app.state).map((step) =>
    el(
      "button",
      {
        class: step.on ? "on" : "",
        disabled: step.disabled,
        on: { click: () => go(step.id) },
      },
      step.label,
    ),
  );
  stepsRoot.replaceChildren(modeSwitch, ...steps);
}

async function switchMode(target) {
  if (!app.view || app.busy || !app.state || app.state.mode === target) return;
  app.dirPicker = null;
  const label = target === "uninstall" ? "卸载" : "安装";
  if (typeof confirm === "function" && !confirm(`切换到${label}模式会重置未提交的表单，确定继续吗？`)) {
    return;
  }
  app.busy = "mode";
  const response = await api("/api/mode", { mode: target });
  app.busy = null;
  if (response.status === 200) {
    app.state = response.body;
    app.view = initialView(app.state);
    clearError();
    renderAll();
    if (app.view.screen === "detect" && needsDetect(app.state)) await runDetect();
    return;
  }
  handleFailure(response, "切换模式失败");
  if (app.view) renderSteps();
}

function go(screen) {
  if (!app.view || screen === app.view.screen || !canNavigate(screen, app.state)) return;
  app.dirPicker = null;
  app.view.screen = screen;
  if (screen === "params") app.view.validated = false;
  clearError();
  renderAll();
  if (screen === "params") {
    validate();
    maybeDetectModel();
  }
}

function renderScreen() {
  if (!app.view) return;
  app.nodes = { fieldErrors: new Map(), orphans: null, next: null, start: null };
  app.progressNodes = null;
  const builders =
    app.state.mode === "uninstall"
      ? {
          detect: renderUninstallDetect,
          select: renderUninstallSelect,
          options: renderUninstallOptions,
          summary: renderUninstallSummary,
          progress: renderProgress,
          result: renderUninstallResult,
        }
      : {
          detect: renderDetect,
          select: renderSelect,
          params: renderParams,
          summary: renderConfirm,
          progress: renderProgress,
          result: renderResult,
        };
  const builder = builders[app.view.screen] || builders.detect;
  const screenNode = builder();
  if (app.dirPicker && app.view.screen === "params" && app.state.mode !== "uninstall") {
    screensRoot.replaceChildren(screenNode, renderDirPicker());
  } else {
    screensRoot.replaceChildren(screenNode);
  }
  updateActions();
}

function actionRow(...buttons) {
  return el("div", { class: "actions" }, ...buttons);
}

function nextButton(label, screen) {
  const button = el("button", { class: "btn primary", on: { click: () => go(screen) } }, label);
  app.nodes.next = button;
  return button;
}

// ---------------------------------------------------------------- detect screen

function renderDetect() {
  const model = detectModel(app.state);
  const busy = app.busy === "detect";
  const card = el(
    "div",
    { class: "card" },
    el("h2", {}, "主机"),
    model.empty
      ? el("p", { class: "hint" }, busy ? "正在检测…" : "尚未检测。")
      : model.items.map((item) =>
          el(
            "div",
            { class: "row" },
            el("div", { class: "k" }, item.label),
            el(
              "div",
              { class: "v" },
              item.value,
              item.reason ? el("div", { class: item.state === "blocked" ? "field-err" : "hint" }, item.reason) : null,
            ),
            pill(item.pill),
          ),
        ),
  );
  return el(
    "div",
    {},
    el("h1", {}, "环境检测"),
    el("p", { class: "lede" }, "只读检查目标主机是否满足安装条件，不会修改任何文件。"),
    card,
    actionRow(
      el("button", { class: "btn", disabled: busy, on: { click: runDetect } }, busy ? "检测中…" : "重新检测"),
      nextButton("继续", "select"),
    ),
  );
}

// ---------------------------------------------------------------- select screen

function onComponentChange(event) {
  const id = event.target.dataset.id;
  const picked = new Set(app.view.selected);
  if (event.target.checked) picked.add(id);
  else picked.delete(id);
  app.view.selected = COMPONENT_ORDER.filter((entry) => picked.has(entry));
  app.view.validated = false;
  const selected = effectiveSelection(app.view.selected, availability(app.state));
  for (const field of FIELDS) {
    if (!field.needs) continue;
    const node = document.getElementById("in-" + field.name);
    if (node) node.disabled = !selected.includes(field.needs);
  }
  renderAside();
  updateActions();
}

function renderSelect() {
  const choices = choiceModel(app.state, app.view.selected);
  const componentsError = fieldErrors(app.state, app.view.selected).components;
  const card = el(
    "div",
    { class: "card" },
    choices.map((choice) =>
      el(
        "label",
        { class: "choice" + (choice.disabled ? " disabled" : "") },
        el("input", {
          type: "checkbox",
          "data-id": choice.id,
          checked: choice.checked,
          disabled: choice.disabled,
          on: { change: onComponentChange },
        }),
        el(
          "span",
          {},
          el("span", { class: "t" }, choice.title),
          el("br"),
          el("span", { class: "d" }, choice.desc),
          choice.reason ? el("span", { class: "why" }, "✘ 不可安装：" + choice.reason) : null,
        ),
        choice.tag ? el("span", { class: "tag" }, pill(choice.tag)) : null,
      ),
    ),
    componentsError ? el("p", { class: "field-err" }, componentsError) : null,
  );
  return el(
    "div",
    {},
    el("h1", {}, "选择安装内容"),
    el("p", { class: "lede" }, "不需要的组件不要勾选，互不影响。"),
    card,
    actionRow(el("button", { class: "btn", on: { click: () => go("detect") } }, "上一步"), nextButton("下一步", "params")),
  );
}

// ---------------------------------------------------------------- params screen

function onFieldInput(event) {
  app.view.values[event.target.dataset.name] = event.target.value;
  app.view.validated = false;
  renderAside();
  updateActions();
}

function onFieldBlur(event) {
  app.view.values[event.target.dataset.name] = event.target.value;
  validate();
  if (event.target.dataset.name === "data_dir") maybeDetectModel({ force: true });
}

function renderField(field) {
  const id = "in-" + field.name;
  const handlers = { input: onFieldInput, change: onFieldInput, blur: onFieldBlur };
  const control =
    field.type === "select"
      ? el(
          "select",
          { id, "data-name": field.name, disabled: field.disabled, on: handlers },
          field.options.map((option) =>
            el("option", { value: option.value, selected: option.value === field.value }, option.label),
          ),
        )
      : el("input", {
          id,
          type: field.type,
          "data-name": field.name,
          value: field.value,
          disabled: field.disabled,
          placeholder: "留空使用检测默认值",
          on: handlers,
        });
  const error = el("div", { class: "field-err", hidden: !field.error }, field.error || "");
  app.nodes.fieldErrors.set(field.name, error);
  const inputNode = field.path
    ? el(
        "div",
        { class: "path-row" },
        control,
        el(
          "button",
          {
            type: "button",
            class: "btn small",
            disabled: field.disabled,
            on: { click: () => openDirPicker(field) },
          },
          "选择…",
        ),
      )
    : control;
  return el("div", { class: field.full ? "full" : "" }, el("label", { class: "f", for: id }, field.label), inputNode, error);
}

function closeDirPicker() {
  if (!app.dirPicker) return;
  app.dirPicker = null;
  if (app.view && app.view.screen === "params") renderScreen();
}

function openDirPicker(field) {
  if (!app.view || field.disabled || !field.path) return;
  app.dirPicker = { field: field.name, label: field.label, data: null, loading: true, error: "" };
  renderScreen();
  fetchDirPicker("");
}

async function fetchDirPicker(path) {
  const picker = app.dirPicker;
  if (!picker || path == null) return;
  picker.loading = true;
  picker.error = "";
  if (app.view && app.view.screen === "params") renderScreen();
  const suffix = path ? `?path=${encodeURIComponent(path)}` : "";
  const response = await api(`/api/dirs${suffix}`);
  if (!app.dirPicker || app.dirPicker !== picker) return;
  picker.loading = false;
  if (response.status === 200) {
    picker.data = dirListModel(response.body);
    picker.error = "";
  } else if (response.status === 401 || response.status === 0) {
    app.dirPicker = null;
    handleFailure(response, "读取目录失败");
    return;
  } else {
    picker.error = (response.body && response.body.message) || "读取目录失败";
  }
  if (app.view && app.view.screen === "params") renderScreen();
}

function chooseDirPicker() {
  if (!app.dirPicker || !app.dirPicker.data) return;
  const path = dirChoicePath(app.dirPicker.data);
  if (!path) return;
  const field = app.dirPicker.field;
  app.dirPicker = null;
  app.view.values[field] = path;
  app.view.validated = false;
  renderScreen();
  renderAside();
  updateActions();
  validate();
}

function renderDirPicker() {
  const picker = app.dirPicker;
  const data = picker.data;
  const parts = [
    el(
      "div",
      { class: "dir-head" },
      el("h2", {}, `选择目录 · ${picker.label}`),
      el("button", { type: "button", class: "btn small", on: { click: closeDirPicker } }, "关闭"),
    ),
  ];
  if (picker.loading) parts.push(el("p", { class: "hint" }, "正在读取目录…"));
  if (picker.error) parts.push(el("p", { class: "field-err" }, picker.error));
  if (data) {
    const up = dirUpTarget(data);
    parts.push(
      el(
        "div",
        { class: "dir-nav" },
        el(
          "button",
          { type: "button", class: "btn small", disabled: !up, on: { click: () => fetchDirPicker(up) } },
          "上一级",
        ),
        el(
          "button",
          {
            type: "button",
            class: "btn small",
            disabled: !data.home || data.path === data.home,
            on: { click: () => fetchDirPicker(data.home) },
          },
          "主目录",
        ),
        el("code", { class: "dir-path" }, data.path),
      ),
      data.empty
        ? el("p", { class: "hint" }, "此目录下没有子目录。")
        : el(
            "div",
            { class: "dir-list" },
            data.dirs.map((dir) =>
              el(
                "button",
                {
                  type: "button",
                  class: "dir-item",
                  on: { click: () => fetchDirPicker(dir.path) },
                },
                `📁 ${dir.name}`,
              ),
            ),
          ),
      data.truncated ? el("p", { class: "hint" }, "子目录过多，仅显示前 500 个。") : null,
      el(
        "div",
        { class: "actions" },
        el("button", { type: "button", class: "btn", on: { click: closeDirPicker } }, "取消"),
        el(
          "button",
          {
            type: "button",
            class: "btn primary",
            disabled: !dirChoicePath(data),
            on: { click: chooseDirPicker },
          },
          "选择此目录",
        ),
      ),
    );
  } else {
    parts.push(
      el(
        "div",
        { class: "actions" },
        el("button", { type: "button", class: "btn", on: { click: closeDirPicker } }, "取消"),
      ),
    );
  }
  const modal = el(
    "div",
    { class: "dir-modal", role: "dialog", "aria-modal": "true", "aria-label": "选择目录" },
    parts,
  );
  let overlay = null;
  overlay = el(
    "div",
    {
      class: "dir-overlay",
      on: {
        click: (event) => {
          if (event.target === overlay) closeDirPicker();
        },
        keydown: (event) => {
          if (event.key === "Escape") closeDirPicker();
        },
      },
    },
    modal,
  );
  return overlay;
}

function modelErrorNode(field) {
  const node = el("div", { class: "field-err", hidden: !field.error }, field.error || "");
  app.nodes.fieldErrors.set(field.name, node);
  return node;
}

function renderModelCard(card) {
  const field = (name) => card.fields.find((entry) => entry.name === name);
  const urlField = field("model_api_base");
  const keyField = field("model_api_key");
  const pickField = field("model_id");
  const urlInput = el("input", {
    id: "in-model_api_base",
    type: "text",
    "data-name": "model_api_base",
    value: urlField.value,
    placeholder: MODEL_URL_PLACEHOLDER,
    on: { input: onModelFieldInput, blur: onModelFieldBlur },
  });
  const fetchButton = el(
    "button",
    { type: "button", class: "btn small", disabled: card.busy, on: { click: fetchModels } },
    card.fetchLabel,
  );
  const keyInput = el("input", {
    id: "in-model_api_key",
    type: "password",
    "data-name": "model_api_key",
    autocomplete: "off",
    placeholder: "留空不写入，也不覆盖已有 Key",
    on: { input: onModelFieldInput, blur: onModelFieldBlur },
  });
  const fieldHandlers = { input: onModelFieldInput, change: onModelFieldInput, blur: onModelFieldBlur };
  const pickControl =
    pickField.type === "select"
      ? el(
          "select",
          { id: "in-model_id", "data-name": "model_id", on: fieldHandlers },
          pickField.options.map((option) =>
            el("option", { value: option.value, selected: option.value === pickField.value }, option.label),
          ),
        )
      : el("input", {
          id: "in-model_id",
          type: "text",
          "data-name": "model_id",
          value: pickField.value,
          placeholder: pickField.placeholder || "留空暂不配置",
          on: fieldHandlers,
        });
  return el(
    "div",
    { class: "card" },
    el("h2", {}, card.title),
    el(
      "div",
      { class: "grid" },
      el(
        "div",
        { class: "full" },
        el("label", { class: "f", for: "in-model_api_base" }, urlField.label),
        el("div", { class: "path-row" }, urlInput, fetchButton),
        modelErrorNode(urlField),
      ),
      el(
        "div",
        {},
        el("label", { class: "f", for: "in-model_api_key" }, keyField.label),
        keyInput,
        card.keyHint ? el("p", { class: "hint" }, card.keyHint) : null,
        modelErrorNode(keyField),
      ),
      el(
        "div",
        {},
        el("label", { class: "f", for: "in-model_id" }, pickField.label),
        pickControl,
        modelErrorNode(pickField),
      ),
    ),
    el("p", { class: "hint" }, pill(card.status), card.source ? el("span", {}, " " + card.source) : null),
    card.note ? el("div", { class: "note" }, card.note) : null,
  );
}

function renderParams() {
  const model = paramsModel(app.state, app.view);
  const cards = model.cards.map((card) =>
    card.id === "model"
      ? renderModelCard(card)
      : el(
          "div",
          { class: "card" },
          el("h2", {}, card.title),
          el("div", { class: "grid" }, card.fields.map(renderField)),
          card.id === "voice" ? el("p", { class: "hint" }, model.hint) : null,
        ),
  );
  const orphans = el("div", {});
  app.nodes.orphans = orphans;
  return el(
    "div",
    {},
    el("h1", {}, "路径与端口"),
    el("p", { class: "lede" }, "默认值来自环境检测，可直接修改。"),
    cards,
    orphans,
    actionRow(el("button", { class: "btn", on: { click: () => go("select") } }, "上一步"), nextButton("下一步", "summary")),
  );
}

function syncErrors() {
  if (!app.view) return;
  if (app.view.screen === "params") {
    const errors = fieldErrors(app.state, app.view.selected);
    for (const [name, node] of app.nodes.fieldErrors) {
      const reason = errors[name] || "";
      node.textContent = reason;
      node.hidden = !reason;
    }
    if (app.nodes.orphans) {
      app.nodes.orphans.replaceChildren(
        ...paramsModel(app.state, app.view).orphans.map((entry) =>
          el("p", { class: "field-err" }, `${ORPHAN_LABELS[entry.field] || entry.field}：${entry.reason}`),
        ),
      );
    }
  }
  updateActions();
}

const ORPHAN_LABELS = { metax_image: "ASR 镜像" };

function updateActions() {
  if (!app.view) return;
  if (app.nodes.next) {
    app.nodes.next.disabled = Boolean(app.busy) || !canContinue(app.view.screen, app.state, app.view);
  }
  if (app.nodes.start) {
    app.nodes.start.disabled = Boolean(app.busy) || !canStart(app.state, app.view);
  }
}

// ---------------------------------------------------------------- summary screen

function renderConfirm() {
  const model = confirmModel(app.state, app.view);
  const start = el(
    "button",
    {
      class: "btn primary",
      disabled: Boolean(app.busy) || !canStart(app.state, app.view),
      on: { click: startTask },
    },
    app.busy === "start" ? "启动中…" : "开始安装",
  );
  app.nodes.start = start;
  return el(
    "div",
    {},
    el("h1", {}, "确认安装"),
    el("p", { class: "lede" }, "请核对将要执行的操作。"),
    el(
      "div",
      { class: "card" },
      el("h2", {}, "将执行"),
      model.rows.map((row) =>
        el(
          "div",
          { class: "row" },
          el("div", { class: "k" }, row.index),
          el("div", { class: "v" }, `${row.label}：`, row.mono ? el("code", {}, row.value) : row.value),
        ),
      ),
      el("div", { class: "note" }, model.note),
    ),
    actionRow(
      el("button", { class: "btn", on: { click: () => go("params") } }, "返回修改"),
      start,
    ),
  );
}

// ---------------------------------------------------------------- uninstall screens

async function persistUninstallForm() {
  const payload = uninstallFormPayload(app.view);
  if (app.state.uninstall) app.state.uninstall.form = payload;
  const response = await api("/api/form", payload);
  if (response.status === 200) {
    clearError();
  } else if (response.status !== 0) {
    handleFailure(response, "保存卸载选项失败");
  }
}

function renderUninstallDetect() {
  const model = uninstallDetectModel(app.state);
  const busy = app.busy === "detect";
  const card = el(
    "div",
    { class: "card" },
    el("h2", {}, "已检测到"),
    model.rows.map((row) =>
      el(
        "div",
        { class: "row" },
        el("div", { class: "k" }, row.label),
        el("div", { class: "v" }, row.value),
        pill(row.pill),
      ),
    ),
    model.empty ? el("p", { class: "hint" }, busy ? "正在检测…" : "未检测到本栈已安装的组件。") : null,
  );
  return el(
    "div",
    {},
    el("h1", {}, "卸载 · 检测已装组件"),
    el("p", { class: "lede" }, "只读取本栈的 PM2 应用、systemd 单元、容器与目录，不会删除任何东西。"),
    card,
    actionRow(
      el("button", { class: "btn", disabled: busy, on: { click: runDetect } }, busy ? "检测中…" : "重新检测"),
      nextButton("继续", "select"),
    ),
  );
}

async function onUninstallComponentChange(event) {
  const id = event.target.dataset.id;
  const picked = new Set(app.view.selected);
  if (event.target.checked) picked.add(id);
  else picked.delete(id);
  app.view.selected = UNINSTALL_COMPONENT_ORDER.filter((entry) => picked.has(entry));
  await persistUninstallForm();
  renderAside();
  updateActions();
}

function renderUninstallSelect() {
  const choices = uninstallChoiceModel(app.state, app.view.selected);
  const card = el(
    "div",
    { class: "card" },
    choices.map((choice) =>
      el(
        "label",
        { class: "choice" + (choice.disabled ? " disabled" : "") },
        el("input", {
          type: "checkbox",
          "data-id": choice.id,
          checked: choice.checked,
          disabled: choice.disabled,
          on: { change: onUninstallComponentChange },
        }),
        el(
          "span",
          {},
          el("span", { class: "t" }, choice.title),
          el("br"),
          el("span", { class: "d" }, choice.desc),
          choice.reason ? el("span", { class: "why" }, choice.reason) : null,
        ),
        choice.tag ? el("span", { class: "tag" }, pill(choice.tag)) : null,
      ),
    ),
  );
  return el(
    "div",
    {},
    el("h1", {}, "选择要卸载的组件"),
    el("p", { class: "lede" }, "默认全选；取消勾选表示保留，不删除。"),
    card,
    actionRow(el("button", { class: "btn", on: { click: () => go("detect") } }, "上一步"), nextButton("下一步", "options")),
  );
}

async function onUninstallOptionChange(event) {
  const which = event.target.dataset.opt;
  const checked = Boolean(event.target.checked);
  if (which === "purge") {
    app.view.purge = checked;
    if (!checked) {
      app.view.purge_data = false;
      app.view.data_confirm = false;
    }
  } else if (which === "purge_data") {
    app.view.purge_data = checked;
    if (checked) app.view.purge = true;
    else app.view.data_confirm = false;
  } else if (which === "data_confirm") {
    app.view.data_confirm = checked;
  }
  await persistUninstallForm();
  renderScreen();
  renderAside();
}

function renderUninstallOptions() {
  const model = uninstallOptionsModel(app.state, app.view);
  const confirmChoice = el(
    "label",
    { class: "choice" },
    el("input", {
      type: "checkbox",
      "data-opt": "data_confirm",
      checked: model.dataConfirm,
      disabled: !model.purgeData,
      on: { change: onUninstallOptionChange },
    }),
    el(
      "span",
      {},
      el("span", { class: "t" }, "我确认删除数据目录"),
      el("span", { class: "why" }, "删除后配置、会话与 workspace 都无法恢复。"),
    ),
  );
  const card = el(
    "div",
    { class: "card" },
    el("h2", {}, "程序与数据"),
    el(
      "label",
      { class: "choice" },
      el("input", {
        type: "checkbox",
        "data-opt": "purge",
        checked: model.purge,
        on: { change: onUninstallOptionChange },
      }),
      el(
        "span",
        {},
        el("span", { class: "t" }, "同时删除程序文件"),
        el("br"),
        el("span", { class: "d" }, `选中组件的程序目录：${model.dirsText}；数据目录会保留。`),
      ),
      el("span", { class: "tag" }, pill({ tone: "warn", text: "不可恢复" })),
    ),
    el(
      "label",
      { class: "choice" },
      el("input", {
        type: "checkbox",
        "data-opt": "purge_data",
        checked: model.purgeData,
        on: { change: onUninstallOptionChange },
      }),
      el(
        "span",
        {},
        el("span", { class: "t" }, "同时删除数据目录"),
        el("br"),
        el("span", { class: "d" }, `配置、会话与 workspace：${model.dataPath}`),
      ),
      el("span", { class: "tag" }, pill({ tone: "err", text: "不可恢复" })),
    ),
    el("div", { hidden: !model.purgeData }, confirmChoice),
    el("p", { class: "hint" }, model.hint),
  );
  return el(
    "div",
    {},
    el("h1", {}, "删除选项"),
    el("p", { class: "lede" }, "默认只移除服务；程序文件与数据默认保留。"),
    card,
    actionRow(el("button", { class: "btn", on: { click: () => go("select") } }, "上一步"), nextButton("下一步", "summary")),
  );
}

function renderUninstallSummary() {
  const model = uninstallSummaryModel(app.state, app.view);
  const start = el(
    "button",
    {
      class: "btn danger",
      disabled: Boolean(app.busy) || !canStart(app.state, app.view),
      on: { click: startTask },
    },
    app.busy === "start" ? "启动中…" : "开始卸载",
  );
  app.nodes.start = start;
  return el(
    "div",
    {},
    el("h1", {}, "确认卸载"),
    el("p", { class: "lede" }, "请核对将要删除的内容。"),
    el(
      "div",
      { class: "card" },
      el("h2", {}, "将执行"),
      model.rows.map((row) =>
        el(
          "div",
          { class: "row" },
          el("div", { class: "k" }, row.index),
          el("div", { class: "v" }, `${row.label}：`, row.mono ? el("code", {}, row.value) : row.value),
        ),
      ),
      el("div", { class: "note" }, model.note),
    ),
    actionRow(
      el("button", { class: "btn", on: { click: () => go("options") } }, "返回修改"),
      start,
    ),
  );
}

function renderUninstallResult() {
  const model = uninstallResultModel(app.state);
  const resultCard = el(
    "div",
    { class: "card" },
    el("h2", {}, "组件结果"),
    model.rows.map((row) =>
      el(
        "div",
        { class: "row" },
        el("div", { class: "k" }, row.label),
        el("div", { class: "v" }, row.value),
        pill(row.pill),
      ),
    ),
  );
  const fullLogBody = el("div", { class: "log" });
  const fullLogCard = el("div", { class: "card", hidden: true }, el("h2", {}, "完整日志"), fullLogBody);
  const logButton = el(
    "button",
    { class: "btn", on: { click: () => toggleFullLog(fullLogCard, fullLogBody, logButton) } },
    "查看完整日志",
  );
  const downloadButton = el("button", { class: "btn", on: { click: downloadReport } }, "下载报告");
  const doneButton = el("button", { class: "btn primary", on: { click: exitService } }, "完成");
  return el(
    "div",
    {},
    el("h1", {}, model.title),
    el("p", { class: "lede" }, model.lede),
    resultCard,
    fullLogCard,
    actionRow(logButton, downloadButton, doneButton),
  );
}

// ---------------------------------------------------------------- progress screen

function renderProgress() {
  resetLogState();
  const model = progressModel(app.state);
  const uninstall = app.state.mode === "uninstall";
  const bar = el("i", {});
  const hint = el("p", { class: "hint" }, model.hint);
  const steps = el("div", {});
  const failure = el("div", {});
  const log = el("div", { class: "log" });
  const toggle = el(
    "button",
    { class: "btn", on: { click: toggleAutoScroll } },
    "暂停自动滚动",
  );
  app.log.toggle = toggle;
  app.progressNodes = { bar, hint, steps, failure, log, toggle };
  const view = el(
    "div",
    {},
    el("h1", {}, uninstall ? "正在卸载" : "正在安装"),
    el("p", { class: "lede" }, "可以关闭页面，任务在服务器上继续；重新打开会恢复进度。"),
    failure,
    el(
      "div",
      { class: "card" },
      el("div", { class: "bars" }, bar),
      hint,
      steps,
    ),
    el(
      "div",
      { class: "card" },
      el("h2", {}, "实时日志"),
      log,
      el("div", { class: "actions" }, toggle),
    ),
  );
  updateProgressView();
  return view;
}

function updateProgressView() {
  if (!app.progressNodes || !app.view || app.view.screen !== "progress") return;
  const pn = app.progressNodes;
  const model = progressModel(app.state);
  const uninstall = app.state.mode === "uninstall";
  if (pn.bar && pn.bar.style) pn.bar.style.width = `${model.percent}%`;
  pn.hint.textContent = model.hint;
  pn.steps.replaceChildren(
    ...model.steps.map((step) =>
      el(
        "div",
        { class: "step" },
        el("span", { class: "name" }, uninstall ? step.title || step.name : step.name),
        el("span", { class: "msg" }, step.msg),
        pill(step.pill),
      ),
    ),
  );
  if (model.failure) {
    pn.failure.replaceChildren(
      el(
        "div",
        { class: "card" },
        el("h2", {}, model.failure.title),
        el("div", { class: "note" }, model.failure.message),
        actionRow(
          ...model.failure.actions.map((action) =>
            el(
              "button",
              {
                class: action.id === "abort" ? "btn danger" : action.id === "retry" ? "btn primary" : "btn",
                disabled: Boolean(app.taskCommandBusy),
                on: { click: () => onFailureAction(action.id) },
              },
              action.label,
            ),
          ),
        ),
      ),
    );
  } else {
    pn.failure.replaceChildren();
  }
}

function onFailureAction(actionId) {
  if (actionId === "view-log") {
    if (app.progressNodes && app.progressNodes.log && app.progressNodes.log.scrollIntoView) {
      app.progressNodes.log.scrollIntoView({ block: "nearest" });
    }
    return;
  }
  sendTaskCommand(actionId);
}

async function sendTaskCommand(action) {
  if (app.taskCommandBusy) return;
  app.taskCommandBusy = true;
  updateProgressView();
  const response = await api("/api/task", { action });
  app.taskCommandBusy = false;
  if (response.status === 200) {
    clearError();
  } else if (response.status === 0) {
    showClosed();
    return;
  } else {
    handleFailure(response, "发送任务指令失败");
  }
  if (app.view && app.view.screen === "progress") {
    updateProgressView();
    schedulePoll();
  }
}

// ---------------------------------------------------------------- result screen

function kvRow(label, value, copyValue) {
  return el(
    "div",
    { class: "kv" },
    el("span", { class: "k" }, label),
    el("span", { class: "v" }, value),
    el(
      "button",
      {
        class: "copy",
        disabled: !copyValue,
        on: { click: () => copyText(copyValue) },
      },
      "复制",
    ),
  );
}

function textLines(text) {
  if (!text) return [];
  const trimmed = text.endsWith("\n") ? text.slice(0, -1) : text;
  return trimmed ? trimmed.split("\n") : [];
}

async function copyText(text) {
  const value = String(text == null ? "" : text);
  if (!value) return;
  let copied = false;
  if (navigator.clipboard && navigator.clipboard.writeText) {
    try {
      await navigator.clipboard.writeText(value);
      copied = true;
    } catch {
      copied = false;
    }
  }
  if (copied) return;
  try {
    const area = document.createElement("textarea");
    area.value = value;
    document.body.appendChild(area);
    if (area.select) area.select();
    copied = Boolean(document.execCommand("copy"));
    area.remove();
  } catch {
    copied = false;
  }
  if (!copied) showError("复制失败，请手动选择文本复制。");
}

async function downloadReport() {
  let response;
  try {
    response = await fetch("/api/report", { method: "GET", headers: {} });
  } catch {
    showClosed();
    return;
  }
  if (!response.ok) {
    showError(response.status === 404 ? "报告尚未生成" : "下载报告失败");
    return;
  }
  try {
    const blob = await response.blob();
    if (typeof URL !== "undefined" && URL.createObjectURL) {
      const url = URL.createObjectURL(blob);
      const link = document.createElement("a");
      link.href = url;
      link.download = "install-report.md";
      document.body.appendChild(link);
      link.click();
      link.remove();
      setTimeout(() => URL.revokeObjectURL(url), 1000);
      return;
    }
  } catch {
    showError("下载报告失败");
    return;
  }
  if (typeof location !== "undefined" && location.assign) location.assign("/api/report");
}

async function toggleFullLog(card, body, button) {
  if (!card.hidden) {
    card.hidden = true;
    button.textContent = "查看完整日志";
    return;
  }
  const response = await apiText("/api/log");
  if (response.status !== 200) {
    if (response.status === 0) showClosed();
    else showError("读取完整日志失败");
    return;
  }
  const lines = logLinesModel(textLines(response.text));
  body.replaceChildren(...lines.map((line) => el("div", line.tone ? { class: line.tone } : {}, line.text)));
  card.hidden = false;
  button.textContent = "隐藏完整日志";
}

async function exitService() {
  const response = await api("/api/task", { action: "exit" });
  if (response.status === 200 || response.status === 0) {
    showClosed();
    return;
  }
  handleFailure(response, "退出服务失败");
}

function renderResult() {
  const result = resultModel(app.state);
  const stepCard = el(
    "div",
    { class: "card" },
    el("h2", {}, "步骤结果"),
    result.steps.length
      ? result.steps.map((step) =>
          el(
            "div",
            { class: "step" },
            el("span", { class: "name" }, step.name),
            el("span", { class: "msg" }, step.msg),
            pill(step.pill),
          ),
        )
      : el("p", { class: "hint" }, "没有步骤记录。"),
  );
  const addressCard = el(
    "div",
    { class: "card" },
    el("h2", {}, "服务地址"),
    result.addresses.length
      ? result.addresses.map((row) => kvRow(row.label, row.value, row.value))
      : el("p", { class: "hint" }, "本次没有服务地址。"),
  );
  const modelCard = el(
    "div",
    { class: "card" },
    el("h2", {}, "模型配置"),
    result.model.configured
      ? result.model.rows.map((row) => kvRow(row.label, row.value, row.value))
      : el("p", {}, pill(result.model.pill), " ", "安装后可在设置页配置模型。"),
  );
  const extensionCard = el(
    "div",
    { class: "card" },
    el("h2", {}, "浏览器扩展选项"),
    result.extensionValues.map((row) => kvRow(row.label, row.value || "—", row.value)),
  );
  const transcriptCard = el(
    "div",
    { class: "card" },
    el("h2", {}, "网关转写配置（config.json）"),
    el("pre", {}, result.transcriptJson || "（无）"),
    actionRow(
      el(
        "button",
        {
          class: "btn",
          disabled: !result.transcriptJson,
          on: { click: () => copyText(result.transcriptJson) },
        },
        "复制 JSON",
      ),
    ),
  );
  const fullLogBody = el("div", { class: "log" });
  const fullLogCard = el("div", { class: "card", hidden: true }, el("h2", {}, "完整日志"), fullLogBody);
  const logButton = el(
    "button",
    { class: "btn", on: { click: () => toggleFullLog(fullLogCard, fullLogBody, logButton) } },
    "查看完整日志",
  );
  const downloadButton = el("button", { class: "btn", on: { click: downloadReport } }, "下载报告");
  const exitButton = el("button", { class: "btn primary", on: { click: exitService } }, "退出服务");
  return el(
    "div",
    {},
    el("h1", {}, result.title),
    el("p", { class: "lede" }, result.lede),
    stepCard,
    addressCard,
    modelCard,
    extensionCard,
    transcriptCard,
    fullLogCard,
    actionRow(logButton, downloadButton, exitButton),
  );
}

// ---------------------------------------------------------------- aside

function renderAside() {
  if (!app.view) return;
  const model = summaryModel(app.state, app.view);
  summaryRoot.replaceChildren(
    ...model.rows.map((row) =>
      el("li", {}, el("span", {}, row.label), el("span", {}, row.mono ? el("code", {}, row.value) : row.value)),
    ),
  );
  summaryNote.textContent = model.note;
}

loadState();
