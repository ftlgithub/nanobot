// DOM wiring for the installer WebUI.
//
// state.js owns every mapping from server state to what a screen shows;
// this file only talks to the server, builds the nodes for that model, and
// keeps stable nodes (field errors, summary, actions) in sync in place so
// typing is never interrupted by a re-render. All user and driver text goes
// through textContent, never innerHTML.

import {
  ACTIVE_SCREENS,
  COMPONENT_ORDER,
  FIELDS,
  availability,
  canContinue,
  choiceModel,
  confirmModel,
  detectModel,
  effectiveSelection,
  fieldErrors,
  formPayload,
  hostLine,
  initialView,
  paramsModel,
  stepsModel,
  summaryModel,
} from "./state.js";

const stepsRoot = document.getElementById("steps");
const hostRoot = document.getElementById("host");
const screensRoot = document.getElementById("screens");
const summaryRoot = document.getElementById("summary");
const summaryNote = document.getElementById("summary-note");
const errorRoot = document.getElementById("app-error");

const app = {
  state: null,
  view: null,
  nodes: { fieldErrors: new Map(), orphans: null, next: null },
  busy: null,
  validating: false,
  queued: false,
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

// ---------------------------------------------------------------- errors

function showError(message) {
  errorRoot.replaceChildren(el("div", { class: "card" }, el("h2", {}, "出错了"), el("p", { class: "field-err" }, message)));
}

function clearError() {
  errorRoot.replaceChildren();
}

function showFatal(title, message) {
  app.view = null;
  stepsRoot.replaceChildren();
  summaryRoot.replaceChildren();
  summaryNote.textContent = "";
  screensRoot.replaceChildren(el("div", { class: "card" }, el("h2", {}, title), el("p", { class: "hint" }, message)));
}

function handleFailure(response, fallback) {
  if (response.status === 401) {
    showFatal("链接无效或已过期", "请到服务器终端查看最新的访问地址。");
    return;
  }
  if (response.status === 0) {
    showError("无法连接安装向导服务，请确认服务仍在运行。");
    return;
  }
  showError((response.body && response.body.message) || fallback);
}

// ---------------------------------------------------------------- server

async function loadState() {
  const response = await api("/api/state");
  if (response.status !== 200) {
    handleFailure(response, "读取页面状态失败");
    return;
  }
  app.state = response.body;
  app.view = initialView(app.state);
  renderAll();
  if (detectModel(app.state).empty) await runDetect();
}

async function runDetect() {
  if (app.busy || !app.view) return;
  app.busy = "detect";
  renderScreen();
  const response = await api("/api/detect", {});
  app.busy = null;
  if (response.status === 200) {
    app.state.detect = { items: response.body.items, components: response.body.components };
    clearError();
  } else {
    handleFailure(response, "环境检测失败，请查看服务器日志");
  }
  if (app.view) renderAll();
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

// ---------------------------------------------------------------- render

function renderAll() {
  if (!app.view) return;
  renderSteps();
  hostRoot.textContent = hostLine(location.hostname, app.state);
  renderScreen();
  renderAside();
}

function renderSteps() {
  stepsRoot.replaceChildren(
    ...stepsModel(app.view.screen).map((step) =>
      el(
        "button",
        {
          class: step.on ? "on" : "",
          disabled: step.disabled,
          on: { click: () => go(step.id) },
        },
        step.label,
      ),
    ),
  );
}

function go(screen) {
  if (!app.view || !ACTIVE_SCREENS.includes(screen)) return;
  app.view.screen = screen;
  if (screen === "params") app.view.validated = false;
  clearError();
  renderAll();
  if (screen === "params") validate();
}

function renderScreen() {
  if (!app.view) return;
  app.nodes = { fieldErrors: new Map(), orphans: null, next: null };
  const builders = { detect: renderDetect, select: renderSelect, params: renderParams, summary: renderConfirm };
  screensRoot.replaceChildren(builders[app.view.screen]());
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
  return el("div", { class: field.full ? "full" : "" }, el("label", { class: "f", for: id }, field.label), control, error);
}

function renderParams() {
  const model = paramsModel(app.state, app.view);
  const cards = model.cards.map((card) =>
    el(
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
  if (!app.nodes.next || !app.view) return;
  app.nodes.next.disabled = Boolean(app.busy) || !canContinue(app.view.screen, app.state, app.view);
}

// ---------------------------------------------------------------- summary screen

function renderConfirm() {
  const model = confirmModel(app.state, app.view);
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
      el("button", { class: "btn primary", disabled: true }, "开始安装"),
    ),
    el("p", { class: "hint" }, "当前版本只覆盖检测、选择、参数与确认；执行安装请在服务器终端运行 install-stack.sh。"),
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
