// Behavior tests for the installer frontend's pure page model.
//
// Run from the repository root:
//   node --test packaging/webui/tests/test_state.mjs
//
// Most cases exercise the exported pure model: it is the frontend's
// contract with the DOM, so they describe what a user sees for a given
// server state. Two wiring regressions mount app.js on a minimal stand-in
// DOM to assert the option values and blur-validation race a user observes.

import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

import {
  ACTIVE_SCREENS,
  canContinue,
  canNavigate,
  canStart,
  choiceModel,
  confirmModel,
  detectModel,
  effectiveSelection,
  fieldErrors,
  formatDuration,
  formPayload,
  hostLine,
  initialView,
  logLineTone,
  logLinesModel,
  nextScreen,
  paramsModel,
  parseComponents,
  progressModel,
  resultModel,
  serializeComponents,
  stepsModel,
  summaryModel,
  availability,
} from "../app/state.js";

const APP_DIR = join(dirname(fileURLToPath(import.meta.url)), "..", "app");

const COMPONENTS = [
  { id: "main", ok: true, reason: "" },
  { id: "extras", ok: true, reason: "" },
  { id: "tts", ok: true, reason: "" },
  { id: "asr", ok: false, reason: "ASR 需要 docker" },
];

function makeState({ items = [], components = COMPONENTS, form = {}, validation = {}, screen = "detect", task = null } = {}) {
  return { mode: "install", screen, form, detect: { items, components }, validation, task };
}

function makeView({ selected = ["main", "tts", "asr"], values = {}, validated = true, pending = null } = {}) {
  return { screen: "params", selected, values, validated, pending };
}

// ---------------------------------------------------------------- navigation

test("six steps are shown, pre-task navigation allows the four form screens only", () => {
  const steps = stepsModel("params");
  assert.equal(steps.length, 6);
  assert.deepEqual(steps.filter((step) => step.on).map((step) => step.id), ["params"]);
  assert.deepEqual(steps.filter((step) => step.disabled).map((step) => step.id), ["progress", "result"]);
  assert.equal(nextScreen("params"), "summary");
  assert.equal(nextScreen("summary"), null);
  assert.deepEqual(ACTIVE_SCREENS, ["detect", "select", "params", "summary", "progress", "result"]);
  assert.equal(canNavigate("summary", makeState()), true);
  assert.equal(canNavigate("progress", makeState()), false);
});

// ---------------------------------------------------------------- detect screen

test("detect rows carry the prototype pill for each state and keep the reason", () => {
  const model = detectModel(makeState({
    items: [
      { id: "os", label: "操作系统", value: "Kylin V11", state: "ok", reason: "" },
      { id: "ports", label: "端口", value: "18790 被占用", state: "warn", reason: "nginx 占用" },
      { id: "gpu", label: "沐曦卡", value: "无", state: "blocked", reason: "仅可安装主程序" },
      { id: "odd", label: "未知", value: "x", state: "surprise", reason: "" },
    ],
  }));
  assert.deepEqual(model.items.map((item) => item.pill), [
    { tone: "ok", text: "✔ 通过" },
    { tone: "warn", text: "⚠ 警告" },
    { tone: "err", text: "✘ 不可用" },
    { tone: "warn", text: "⚠ 警告" },
  ]);
  assert.equal(model.items[1].reason, "nginx 占用");
  assert.equal(model.empty, false);
  assert.equal(detectModel(makeState()).empty, true);
});

test("host line joins the browsing host and the detected OS, never a hardcoded one", () => {
  const state = makeState({ items: [{ id: "os", label: "操作系统", value: "Kylin V11", state: "ok", reason: "" }] });
  assert.equal(hostLine("192.168.12.26", state), "192.168.12.26 · Kylin V11");
  assert.equal(hostLine("127.0.0.1", makeState()), "127.0.0.1");
});

// ---------------------------------------------------------------- select screen

test("unavailable components are disabled with a reason and an error tag", () => {
  const choices = choiceModel(makeState(), ["main", "tts", "asr"]);
  const asr = choices.find((choice) => choice.id === "asr");
  assert.deepEqual(asr, {
    id: "asr",
    title: "ASR 语音识别",
    desc: "Qwen3-ASR-0.6B · vLLM · GPU1",
    checked: false,
    disabled: true,
    reason: "ASR 需要 docker",
    tag: { tone: "err", text: "✘ 不可安装" },
  });
  assert.equal(choices.find((choice) => choice.id === "main").checked, true);
  assert.equal(choices.find((choice) => choice.id === "extras").checked, false);
  assert.equal(choices.find((choice) => choice.id === "tts").tag.tone, "ok");
});

test("before the first detection every component is unknown and not installable", () => {
  const choices = choiceModel(makeState({ components: [] }), ["main"]);
  assert.equal(choices.every((choice) => choice.disabled), true);
  assert.equal(choices.every((choice) => choice.reason === "尚未检测"), true);
  assert.equal(choices.every((choice) => choice.checked === false), true);
  assert.equal(canContinue("select", makeState({ components: [] }), makeView()), false);
});

test("component text round-trips in canonical order without duplicates", () => {
  assert.deepEqual(parseComponents("tts,main,tts,zzz"), ["main", "tts"]);
  assert.equal(serializeComponents(["asr", "main"]), "main,asr");
  assert.equal(serializeComponents([]), "");
});

// ---------------------------------------------------------------- summary

test("summary follows selection and fields, and never lists an unavailable component", () => {
  const state = makeState();
  const view = makeView({
    selected: ["main", "tts", "asr"],
    values: {
      prefix: "/root/dct-ai",
      gw_port: "18790",
      ws_port: "8765",
      tts_port: "8081",
      asr_port: "9100",
      tts_host: "0.0.0.0",
      resident_mode: "pm2",
      lan_mode: "off",
    },
  });
  assert.deepEqual(effectiveSelection(view.selected, availability(state)), ["main", "tts"]);
  const summary = summaryModel(state, view);
  assert.deepEqual(summary.rows, [
    { label: "组件", value: "主程序、TTS" },
    { label: "安装目录", value: "/root/dct-ai", mono: true },
    { label: "端口", value: "18790 / 8765 / 8081", mono: true },
    { label: "常驻", value: "PM2（隔离）" },
    { label: "局域网", value: "TTS 开放 · 网关关闭并还原" },
  ]);
  assert.equal(summary.note, "只操作本栈应用，不影响主机上其他 PM2 应用。");
});

test("summary shows defaults instead of inventing values, and updates per checkbox", () => {
  const state = makeState();
  const empty = summaryModel(state, makeView({ selected: ["main"], values: {} }));
  assert.deepEqual(empty.rows.map((row) => row.value), ["主程序", "默认", "默认", "默认", "网关保持现状"]);
  const ttsOnly = summaryModel(state, makeView({ selected: ["main", "tts", "asr"], values: { tts_port: "9001" } }));
  assert.equal(ttsOnly.rows.find((row) => row.label === "端口").value, "9001");
  assert.equal(ttsOnly.rows.find((row) => row.label === "组件").value, "主程序、TTS");
});

test("confirm card numbers every fact, including the data directory", () => {
  const confirm = confirmModel(makeState(), makeView({ selected: ["main"], values: { prefix: "/srv/dct", data_dir: "/srv/dct/data" } }));
  assert.deepEqual(confirm.rows.map((row) => row.index), ["1", "2", "3", "4", "5", "6"]);
  assert.deepEqual(confirm.rows.filter((row) => row.label === "数据目录").map((row) => row.value), ["/srv/dct/data"]);
  assert.match(confirm.note, /dump\.pm2/);
});

// ---------------------------------------------------------------- params

test("errors are relevant to the selection and land under their field", () => {
  const validation = {
    prefix: { ok: true, reason: "" },
    gw_port: { ok: false, reason: "无效端口：0" },
    asr_dir: { ok: false, reason: "ASR 目录不可写" },
    metax_image: { ok: false, reason: "未找到镜像" },
  };
  const state = makeState({ validation });
  assert.deepEqual(fieldErrors(state, ["main"]), { gw_port: "无效端口：0" });
  // ASR is unavailable here, so even a remembered selection cannot surface its errors.
  assert.deepEqual(fieldErrors(state, ["main", "asr"]), { gw_port: "无效端口：0" });

  const asrState = makeState({
    validation,
    components: COMPONENTS.map((entry) => (entry.id === "asr" ? { id: "asr", ok: true, reason: "" } : entry)),
  });
  assert.deepEqual(fieldErrors(asrState, ["main", "asr"]), {
    gw_port: "无效端口：0",
    asr_dir: "ASR 目录不可写",
    metax_image: "未找到镜像",
  });
  const model = paramsModel(asrState, makeView({ selected: ["main", "asr"] }));
  assert.equal(model.cards[0].fields.find((field) => field.name === "gw_port").error, "无效端口：0");
  assert.deepEqual(model.orphans, [{ field: "metax_image", reason: "未找到镜像" }]);
  assert.equal(model.cards[1].fields.find((field) => field.name === "tts_dir").full, true);
});

test("a field is disabled while its component is not selected", () => {
  const model = paramsModel(makeState(), makeView({ selected: ["main"] }));
  const field = (name) => model.cards.flatMap((card) => card.fields).find((entry) => entry.name === name);
  assert.equal(field("tts_port").disabled, true);
  assert.equal(field("asr_gpu").disabled, true);
  assert.equal(field("gw_port").disabled, false);
  assert.equal(field("resident_mode").disabled, false);
});

test("next is blocked by an error until it is fixed, but not by errors of unselected components", () => {
  const state = makeState({ validation: { gw_port: { ok: false, reason: "无效端口：0" } } });
  assert.equal(canContinue("params", state, makeView({ selected: ["main"], validated: true })), false);
  assert.equal(canContinue("params", state, makeView({ selected: ["main"], validated: false })), false);
  assert.equal(canContinue("params", makeState(), makeView({ selected: ["main"], validated: true })), true);

  const asrState = makeState({
    validation: { asr_dir: { ok: false, reason: "x" } },
    components: COMPONENTS.map((entry) => (entry.id === "asr" ? { id: "asr", ok: true, reason: "" } : entry)),
  });
  assert.equal(canContinue("params", asrState, makeView({ selected: ["main"], validated: true })), true);
  assert.equal(canContinue("params", asrState, makeView({ selected: ["asr"], validated: true })), false);
  assert.equal(canContinue("params", makeState(), makeView({ pending: "validate" })), false);
});

// ---------------------------------------------------------------- payload

test("validate payload carries active fields and the effective component list only", () => {
  const state = makeState();
  const view = makeView({
    selected: ["main", "tts", "asr"],
    values: {
      prefix: "/root/dct-ai",
      gw_port: "18790",
      ws_port: "",
      tts_port: "8081",
      asr_port: "9100",
      asr_dir: "/opt/asr",
    },
  });
  assert.deepEqual(formPayload(state, view), {
    prefix: "/root/dct-ai",
    gw_port: "18790",
    tts_port: "8081",
    components: "main,tts",
  });
});

test("initial view restores the server form and drops unknown values", () => {
  const view = initialView(makeState({
    screen: "params",
    form: { prefix: "/srv/dct", components: "tts,main", nope: "x" },
    validation: { prefix: { ok: true, reason: "" } },
  }));
  assert.equal(view.screen, "params");
  assert.deepEqual(view.selected, ["main", "tts"]);
  assert.deepEqual(view.values, { prefix: "/srv/dct" });
  assert.equal(view.validated, true);
  const fresh = initialView(makeState({ screen: "progress" }));
  assert.equal(fresh.screen, "progress");
  const activeTask = {
    id: "task-1",
    status: "running",
    steps: [],
    progress: { done: 0, total: 0, percent: 0 },
  };
  assert.equal(initialView(makeState({ screen: "detect", task: activeTask })).screen, "progress");
  const finishedTask = { ...activeTask, status: "succeeded" };
  assert.equal(initialView(makeState({ screen: "progress", task: finishedTask })).screen, "result");
});

// ---------------------------------------------------------------- execution / result

test("task navigation keeps another tab on progress and then result", () => {
  const active = makeState({ task: { id: "t", status: "running", steps: [], progress: {} } });
  assert.deepEqual(
    stepsModel("progress", active).filter((step) => !step.disabled).map((step) => step.id),
    ["progress"],
  );
  assert.equal(canNavigate("progress", active), true);
  assert.equal(canNavigate("summary", active), false);
  const awaiting = makeState({ task: { id: "t", status: "awaiting", steps: [], progress: {} } });
  assert.equal(canNavigate("progress", awaiting), true);
  assert.equal(canNavigate("result", awaiting), false);
  const finished = makeState({ task: { id: "t", status: "failed", steps: [], progress: {} } });
  assert.deepEqual(
    stepsModel("result", finished).filter((step) => !step.disabled).map((step) => step.id),
    ["result"],
  );
  assert.equal(canNavigate("progress", finished), false);
});

test("start is enabled only from a valid confirm view with no existing task", () => {
  const state = makeState();
  const view = makeView({
    selected: ["main", "tts"],
    values: { prefix: "/srv/dct" },
    validated: true,
  });
  view.screen = "summary";
  assert.equal(canStart(state, view), true);
  assert.equal(canStart(state, { ...view, validated: false }), false);
  assert.equal(canStart(state, { ...view, screen: "params" }), false);
  assert.equal(canStart({ ...state, task: { id: "t", status: "succeeded" } }, view), false);
  assert.equal(canStart(makeState({ validation: { prefix: { ok: false, reason: "bad" } } }), view), false);
  const selectedNone = { ...view, selected: [] };
  assert.equal(canStart(state, selectedNone), false);
});

test("duration formatting matches the progress copy", () => {
  assert.equal(formatDuration(0), "0 秒");
  assert.equal(formatDuration(500), "0.5 秒");
  assert.equal(formatDuration(1234), "1.2 秒");
  assert.equal(formatDuration(45000), "45 秒");
  assert.equal(formatDuration(72000), "1 分 12 秒");
  assert.equal(formatDuration(3900000), "1 小时 5 分");
});

test("progress model maps steps, percent, elapsed and failed-step actions", () => {
  const state = {
    ...makeState(),
    task: {
      id: "task-1",
      status: "awaiting",
      progress: { done: 1, total: 4, percent: 33 },
      elapsed_ms: 1234,
      failed_step: "config",
      steps: [
        { id: "main", title: "安装主程序", detail: "安装到 /srv/dct", state: "done", duration_ms: 1200 },
        { id: "config", title: "初始化配置", detail: "生成 config.json", state: "failed", duration_ms: 700 },
        { id: "gateway", title: "启动网关", detail: "", state: "pending", duration_ms: 0 },
        { id: "tts", title: "安装 TTS", detail: "语音服务", state: "already_ready", duration_ms: 0 },
      ],
    },
  };
  const model = progressModel(state);
  assert.equal(model.percent, 33);
  assert.equal(model.hint, "33% · 已用时 1.2 秒");
  assert.equal(model.steps[0].pill.text, "✔ 成功");
  assert.match(model.steps[0].msg, /耗时 1\.2 秒/);
  assert.equal(model.steps[1].pill.text, "✘ 失败");
  assert.equal(model.steps[2].pill.tone, "plain");
  assert.equal(model.steps[2].pill.text, "等待");
  assert.equal(model.steps[3].pill.text, "已就绪跳过");
  assert.equal(model.failedStep, "config");
  assert.match(model.failure.title, /config/);
  assert.deepEqual(
    model.failure.actions.map((action) => action.id),
    ["retry", "skip", "view-log", "abort"],
  );
  assert.deepEqual(
    model.failure.actions.map((action) => action.label),
    ["重试该项", "跳过继续", "查看日志", "中止"],
  );
  const running = progressModel({
    task: {
      status: "running",
      progress: { done: 1, total: 4, percent: 25 },
      steps: [
        { id: "main", state: "done", duration_ms: 100 },
        { id: "config", state: "running", title: "初始化配置", detail: "生成 config.json" },
      ],
    },
  });
  assert.equal(running.failure, null);
  assert.equal(running.steps[1].pill.tone, "info");
  assert.equal(running.steps[1].msg, "生成 config.json");
});

test("result model shows exit code, addresses, exactly three extension values and no platform", () => {
  const state = {
    ...makeState(),
    task: {
      id: "task-1",
      status: "succeeded",
      exit_code: 0,
      steps: [
        { id: "main", title: "安装主程序", detail: "完成", state: "done", duration_ms: 100 },
        { id: "config", title: "初始化配置", detail: "已存在", state: "already_ready", duration_ms: 0 },
        { id: "tts", title: "安装 TTS", detail: "跳过", state: "skipped", duration_ms: 200 },
      ],
      result: {
        exit_code: 0,
        addresses: {
          gateway: "192.168.12.26:8765",
          health: "127.0.0.1:18790/health",
          tts: "192.168.12.26:8081",
          asr: "127.0.0.1:9100/v1/audio/transcriptions",
        },
        extension_values: {
          gateway: "192.168.12.26:8765",
          tts: "192.168.12.26:8081",
          client_id: "dct-extension",
          platform: "platform.invalid:9000",
        },
        transcript_json: '"transcription": {"enabled": true}',
        kept: ["config"],
        failed: ["tts"],
      },
    },
  };
  const model = resultModel(state);
  assert.equal(model.title, "安装完成");
  assert.match(model.lede, /退出码 0/);
  assert.equal(model.exitCode, 0);
  assert.equal(model.addresses.length, 4);
  assert.deepEqual(
    model.extensionValues.map((row) => [row.key, row.label, row.value]),
    [
      ["gateway", "网关地址", "192.168.12.26:8765"],
      ["tts", "语音合成地址", "192.168.12.26:8081"],
      ["client_id", "客户端标识", "dct-extension"],
    ],
  );
  assert.equal(JSON.stringify(model).includes("platform"), false);
  assert.equal(model.transcriptJson, '"transcription": {"enabled": true}');
  assert.equal(model.steps[1].pill.text, "已就绪跳过");
  assert.equal(model.steps[2].pill.text, "失败后跳过");
  assert.equal(model.succeeded, true);
  const failed = resultModel({ task: { status: "failed", exit_code: 1, steps: [], result: null } });
  assert.equal(failed.title, "安装失败");
  assert.match(failed.lede, /退出码 1/);
  assert.equal(failed.extensionValues.length, 3);
});

test("log lines keep the prototype tone classes and preserve text", () => {
  assert.equal(logLineTone("==> step main start"), "run");
  assert.equal(logLineTone("✔ main"), "ok");
  assert.equal(logLineTone("✘ main"), "err");
  assert.equal(logLineTone("协议错误：bad json"), "err");
  assert.equal(logLineTone("plain <script> text"), "");
  assert.deepEqual(logLinesModel(["==> start", "<script>"]), [
    { text: "==> start", tone: "run" },
    { text: "<script>", tone: "" },
  ]);
});

// ---------------------------------------------------------------- DOM wiring

class FakeNode {
  constructor(tag, text = "") {
    this.tagName = tag ? tag.toUpperCase() : "#text";
    this.attrs = new Map();
    this.children = [];
    this.listeners = new Map();
    this.parent = null;
    this._text = text;
  }

  setAttribute(name, value) {
    this.attrs.set(name, String(value));
  }

  getAttribute(name) {
    return this.attrs.has(name) ? this.attrs.get(name) : null;
  }

  hasAttribute(name) {
    return this.attrs.has(name);
  }

  append(...nodes) {
    for (const node of nodes) {
      node.parent = this;
      this.children.push(node);
    }
  }

  replaceChildren(...nodes) {
    this.children = [];
    for (const node of nodes) {
      node.parent = this;
      this.children.push(node);
    }
  }

  addEventListener(type, handler) {
    if (!this.listeners.has(type)) this.listeners.set(type, []);
    this.listeners.get(type).push(handler);
  }

  dispatch(type) {
    for (const handler of this.listeners.get(type) || []) handler({ target: this });
  }

  get textContent() {
    return this.children.length ? this.children.map((child) => child.textContent).join("") : this._text;
  }

  set textContent(value) {
    this.children = [];
    this._text = String(value);
  }

  get className() {
    return this.getAttribute("class") || "";
  }

  set className(value) {
    this.setAttribute("class", value);
  }

  get hidden() {
    return this.hasAttribute("hidden");
  }

  set hidden(value) {
    if (value) this.setAttribute("hidden", "");
    else this.attrs.delete("hidden");
  }

  get disabled() {
    return this.hasAttribute("disabled");
  }

  set disabled(value) {
    if (value) this.setAttribute("disabled", "");
    else this.attrs.delete("disabled");
  }

  get dataset() {
    const data = {};
    for (const [name, value] of this.attrs) {
      if (name.startsWith("data-")) data[name.slice(5)] = value;
    }
    return data;
  }

  get options() {
    return this.children.filter((child) => child.tagName === "OPTION");
  }

  get value() {
    if (this.tagName === "OPTION") {
      return this.hasAttribute("value") ? this.getAttribute("value") : this.textContent;
    }
    if (this.tagName === "SELECT") {
      const selected = this.options.find((option) => option.hasAttribute("selected"));
      return selected ? selected.value : this.options[0] ? this.options[0].value : "";
    }
    if (this._value !== undefined) return this._value;
    return this.getAttribute("value") || "";
  }

  set value(next) {
    const value = String(next);
    if (this.tagName === "SELECT") {
      for (const option of this.options) {
        if (option.value === value) option.setAttribute("selected", "");
        else option.attrs.delete("selected");
      }
      return;
    }
    this._value = value;
  }
}

function findNode(root, predicate) {
  if (predicate(root)) return root;
  for (const child of root.children) {
    const found = findNode(child, predicate);
    if (found) return found;
  }
  return null;
}

function jsonResponse(status, body) {
  return { status, json: async () => body };
}

function textResponse(status, text) {
  return { status, text: async () => text };
}

function flush() {
  return new Promise((resolve) => setTimeout(resolve, 0));
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function waitFor(predicate, timeout = 3000, interval = 10) {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    if (predicate()) return true;
    await sleep(interval);
  }
  return false;
}

function screenHeading(root) {
  const heading = findNode(root, (node) => node.tagName === "H1" || node.tagName === "H2");
  return heading ? heading.textContent : "";
}

function buttonLabels(root) {
  const labels = [];
  const walk = (node) => {
    if (node.tagName === "BUTTON") labels.push(node.textContent.trim());
    for (const child of node.children) walk(child);
  };
  walk(root);
  return labels;
}

function findButton(root, label) {
  return findNode(root, (node) => node.tagName === "BUTTON" && node.textContent.trim() === label);
}

let appImportSeq = 0;

async function withApp(state, validateHandler, run, handlers = {}) {
  const roots = new Map(
    ["steps", "host", "screens", "summary", "summary-note", "app-error"].map((id) => [id, new FakeNode("div")]),
  );
  const requests = [];
  const document = {
    getElementById(id) {
      if (roots.has(id)) return roots.get(id);
      for (const root of roots.values()) {
        const found = findNode(root, (node) => node.getAttribute("id") === id);
        if (found) return found;
      }
      return null;
    },
    createElement(tag) {
      return new FakeNode(tag);
    },
    createTextNode(text) {
      return new FakeNode(null, String(text));
    },
  };
  const globals = {
    document: globalThis.document,
    Node: globalThis.Node,
    fetch: globalThis.fetch,
    location: globalThis.location,
  };
  globalThis.document = document;
  globalThis.Node = FakeNode;
  globalThis.location = { hostname: "127.0.0.1" };
  globalThis.fetch = async (path, fetchOptions = {}) => {
    const record = {
      path,
      method: fetchOptions.method || "GET",
      body: fetchOptions.body ? JSON.parse(fetchOptions.body) : null,
    };
    requests.push(record);
    if (handlers.fetch) return handlers.fetch(record, requests);
    if (path === "/api/state") return jsonResponse(200, state);
    if (path === "/api/validate") return validateHandler(record, requests);
    throw new Error(`unexpected request: ${path}`);
  };
  const app = {
    findById: (id) => document.getElementById(id),
    screens: () => roots.get("screens"),
    steps: () => roots.get("steps"),
    summary: () => roots.get("summary"),
    error: () => roots.get("app-error"),
    nextButton: () =>
      findNode(roots.get("screens"), (node) => node.tagName === "BUTTON" && node.textContent === "下一步"),
    fieldError: (name) => app.findById("in-" + name).parent.children.find((node) => node.className === "field-err"),
    summaryRow: (label) =>
      roots.get("summary").children.find((li) => li.children[0].textContent === label).children[1].textContent,
  };
  try {
    await import(pathToFileURL(join(APP_DIR, "app.js")).href + `?mount=${++appImportSeq}`);
    await flush();
    await run(app, requests);
  } finally {
    for (const [key, value] of Object.entries(globals)) {
      if (value === undefined) delete globalThis[key];
      else globalThis[key] = value;
    }
  }
}

const DETECT_ITEMS = [{ id: "os", label: "操作系统", value: "Kylin V11", state: "ok", reason: "" }];

test("default select options submit an empty value instead of their Chinese label", async () => {
  const state = makeState({
    items: DETECT_ITEMS,
    screen: "params",
    form: { components: "main,tts", tts_host: "0.0.0.0", resident_mode: "pm2", lan_mode: "on" },
  });
  await withApp(state, () => jsonResponse(200, { fields: [] }), async (app, requests) => {
    for (const name of ["tts_host", "resident_mode", "lan_mode"]) {
      const select = app.findById("in-" + name);
      const first = select.options[0];
      assert.equal(first.getAttribute("value"), "", `${name} default option must carry value=""`);
      assert.equal(first.value, "", `${name} default option value must be empty`);
      select.value = first.value;
      select.dispatch("change");
      select.dispatch("blur");
      await flush();
    }
    const validations = requests.filter((request) => request.path === "/api/validate");
    assert.equal(validations.length, 3);
    assert.deepEqual(validations.at(-1).body, { components: "main,tts" });
    assert.equal(app.summaryRow("常驻"), "默认");
    assert.equal(app.summaryRow("局域网"), "TTS 默认 · 网关保持现状");
    assert.equal(app.nextButton().disabled, false);
  });
});

test("a stale validation response cannot validate a changed field or enable Next", async () => {
  const state = makeState({
    items: DETECT_ITEMS,
    screen: "params",
    form: { components: "main" },
  });
  const pending = [];
  await withApp(
    state,
    () => new Promise((resolve) => pending.push(resolve)),
    async (app, requests) => {
      const input = app.findById("in-gw_port");
      input.value = "18888";
      input.dispatch("blur");
      assert.equal(pending.length, 1);
      assert.equal(requests.at(-1).body.gw_port, "18888");
      input.value = "0";
      input.dispatch("input");
      pending[0](jsonResponse(200, { fields: [{ field: "gw_port", ok: true, reason: "" }] }));
      await flush();
      assert.equal(app.nextButton().disabled, true, "stale OK response must not enable Next");
      input.dispatch("blur");
      assert.equal(pending.length, 2);
      assert.equal(requests.at(-1).body.gw_port, "0");
      pending[1](jsonResponse(200, { fields: [{ field: "gw_port", ok: false, reason: "无效端口：0" }] }));
      await flush();
      assert.equal(app.nextButton().disabled, true);
      assert.equal(app.fieldError("gw_port").textContent, "无效端口：0");
      assert.equal(app.fieldError("gw_port").hidden, false);
      input.value = "18889";
      input.dispatch("input");
      input.dispatch("blur");
      assert.equal(pending.length, 3);
      pending[2](jsonResponse(200, { fields: [{ field: "gw_port", ok: true, reason: "" }] }));
      await flush();
      assert.equal(app.fieldError("gw_port").hidden, true);
      assert.equal(app.nextButton().disabled, false);
    },
  );
});

// ---------------------------------------------------------------- service lifecycle

function runningTaskState() {
  return makeState({
    items: DETECT_ITEMS,
    task: {
      id: "task-1",
      kind: "install",
      status: "running",
      steps: [{ id: "main", title: "安装主程序", detail: "安装到 /srv/dct", state: "running", duration_ms: 0 }],
      progress: { done: 0, total: 1, percent: 0 },
      elapsed_ms: 10,
      log_offset: 0,
      exit_code: null,
      failed_step: null,
      result: null,
      error: null,
    },
  });
}

function finishedTaskState() {
  const state = runningTaskState();
  return {
    ...state,
    screen: "result",
    task: {
      ...state.task,
      status: "succeeded",
      steps: [{ id: "main", title: "安装主程序", detail: "安装到 /srv/dct", state: "done", duration_ms: 350 }],
      progress: { done: 1, total: 1, percent: 100 },
      elapsed_ms: 350,
      exit_code: 0,
      result: {
        exit_code: 0,
        addresses: {
          gateway: "192.0.2.10:8765",
          health: "127.0.0.1:18790/health",
          tts: "192.0.2.10:8081",
        },
        extension_values: {
          gateway: "192.0.2.10:8765",
          tts: "http://192.0.2.10:8081",
          client_id: "qa-client-id",
        },
        transcript_json: '"transcription": {"enabled": true}',
        kept: [],
        failed: [],
      },
    },
  };
}

test("default no-keep-alive: a terminal result keeps watching the service and switches to closed", async () => {
  for (let round = 0; round < 3; round++) {
    const running = runningTaskState();
    const finished = finishedTaskState();
    let statePolls = 0;
    let serviceClosed = false;
    await withApp(
      running,
      null,
      async (app, requests) => {
        assert.equal(
          await waitFor(() => screenHeading(app.screens()) === "安装完成"),
          true,
          `round ${round}: terminal task must render the result first`,
        );
        assert.equal(
          await waitFor(() => screenHeading(app.screens()) === "安装向导已关闭", 2500),
          true,
          `round ${round}: page must switch to closed once the server exits`,
        );
        assert.deepEqual(buttonLabels(app.screens()), [], `round ${round}: closed page keeps no result actions`);
        assert.equal(app.steps().children.length, 0);
        assert.equal(app.summary().children.length, 0);
        assert.equal(app.error().children.length, 0);
        const pollsAfterClose = requests.filter((request) => request.path === "/api/state").length;
        await sleep(350);
        assert.equal(
          requests.filter((request) => request.path === "/api/state").length,
          pollsAfterClose,
          `round ${round}: polling stops once closed`,
        );
        assert.equal(serviceClosed, true);
      },
      {
        fetch(record) {
          if (record.path !== "/api/state") throw new Error(`unexpected request: ${record.path}`);
          statePolls += 1;
          if (statePolls === 1) return jsonResponse(200, running);
          if (statePolls <= 2 + round) return jsonResponse(200, finished);
          serviceClosed = true;
          return Promise.reject(new TypeError("fetch failed"));
        },
      },
    );
  }
});

test("default no-keep-alive: refreshing onto a finished result still switches to closed", async () => {
  const finished = finishedTaskState();
  let statePolls = 0;
  await withApp(
    finished,
    null,
    async (app) => {
      assert.equal(screenHeading(app.screens()), "安装完成");
      assert.equal(
        await waitFor(() => screenHeading(app.screens()) === "安装向导已关闭", 1500),
        true,
        "a page loaded on the result must still notice the server exit",
      );
      assert.deepEqual(buttonLabels(app.screens()), []);
    },
    {
      fetch(record) {
        if (record.path !== "/api/state") throw new Error(`unexpected request: ${record.path}`);
        statePolls += 1;
        if (statePolls === 1) return jsonResponse(200, finished);
        return Promise.reject(new TypeError("fetch failed"));
      },
    },
  );
});

test("default no-keep-alive: a result action against an exited server shows closed instead of a stale error", async () => {
  const state = finishedTaskState();
  await withApp(
    state,
    null,
    async (app) => {
      assert.equal(screenHeading(app.screens()), "安装完成");
      const download = findButton(app.screens(), "下载报告");
      assert.ok(download, "result screen must show the report action");
      download.dispatch("click");
      assert.equal(
        await waitFor(() => screenHeading(app.screens()) === "安装向导已关闭", 1500),
        true,
        "download against an exited server must show the closed page",
      );
      assert.deepEqual(buttonLabels(app.screens()), []);
      assert.equal(app.error().children.length, 0, "closed page must not keep the stale action error");
    },
    {
      fetch(record) {
        if (record.path === "/api/report") return Promise.reject(new TypeError("fetch failed"));
        if (record.path === "/api/state") return jsonResponse(200, state);
        throw new Error(`unexpected request: ${record.path}`);
      },
    },
  );
});

test("--keep-alive: result stays live while polling, keeps full log open, and exits on demand", async () => {
  const running = runningTaskState();
  const finished = finishedTaskState();
  let statePolls = 0;
  await withApp(
    running,
    null,
    async (app, requests) => {
      assert.equal(
        await waitFor(() => screenHeading(app.screens()) === "安装完成"),
        true,
        "finished task renders the result screen",
      );
      const text = app.screens().textContent;
      assert.match(text, /退出码 0/);
      assert.match(text, /192\.0\.2\.10:8765/);
      assert.match(text, /qa-client-id/);
      assert.match(text, /"transcription": \{"enabled": true\}/);
      const labels = buttonLabels(app.screens());
      for (const label of ["查看完整日志", "下载报告", "退出服务", "复制 JSON"]) {
        assert.ok(labels.includes(label), `result screen must keep the ${label} action`);
      }
      const log = findButton(app.screens(), "查看完整日志");
      log.dispatch("click");
      assert.equal(await waitFor(() => log.textContent === "隐藏完整日志"), true, "full log opens");
      const fullLog = findNode(
        app.screens(),
        (node) => node.tagName === "DIV" && node.className === "card" && node.children[0] && node.children[0].textContent === "完整日志",
      );
      assert.ok(fullLog, "full log card exists");
      assert.equal(fullLog.hidden, false);
      const pollsAtResult = requests.filter((request) => request.path === "/api/state").length;
      assert.equal(
        await waitFor(() => requests.filter((request) => request.path === "/api/state").length > pollsAtResult, 1500),
        true,
        "keep-alive result keeps watching the service",
      );
      assert.equal(screenHeading(app.screens()), "安装完成", "a live server must not close the result");
      assert.equal(fullLog.hidden, false, "lifecycle polling must not re-render the result");
      assert.equal(log.textContent, "隐藏完整日志");
      const exit = findButton(app.screens(), "退出服务");
      exit.dispatch("click");
      assert.equal(
        await waitFor(() => screenHeading(app.screens()) === "安装向导已关闭"),
        true,
        "exit service closes the page",
      );
      assert.deepEqual(buttonLabels(app.screens()), []);
      const pollsAfterClose = requests.filter((request) => request.path === "/api/state").length;
      await sleep(350);
      assert.equal(
        requests.filter((request) => request.path === "/api/state").length,
        pollsAfterClose,
        "polling stops after exit service",
      );
    },
    {
      fetch(record) {
        if (record.path === "/api/state") {
          statePolls += 1;
          return jsonResponse(200, statePolls === 1 ? running : finished);
        }
        if (record.path === "/api/log") return textResponse(200, "==> step main start\nmain done\n");
        if (record.path === "/api/task" && record.method === "POST") return jsonResponse(200, { ok: true });
        throw new Error(`unexpected request: ${record.path}`);
      },
    },
  );
});

// ---------------------------------------------------------------- offline resources

test("frontend assets are self-contained: no external URLs and no inline script", () => {
  const files = [];
  const walk = (dir) => {
    for (const name of readdirSync(dir)) {
      const path = join(dir, name);
      if (statSync(path).isDirectory()) walk(path);
      else files.push(path);
    }
  };
  walk(APP_DIR);
  assert.ok(files.length > 0);
  for (const path of files) {
    const text = readFileSync(path, "utf8");
    assert.doesNotMatch(text, /https?:\/\//i, `${path} references the network`);
    assert.doesNotMatch(text, /@import|url\(\s*['"]?(?:https?:)?\/\//i, `${path} loads a remote asset`);
  }
  const html = readFileSync(join(APP_DIR, "index.html"), "utf8");
  for (const match of html.matchAll(/<script\b([^>]*)>/gi)) {
    assert.match(match[1], /\bsrc=/, "index.html must not contain an inline script");
  }
  assert.doesNotMatch(html, /\sstyle=/, "inline styles are blocked by default-src 'self'");
  assert.doesNotMatch(html, /\son[a-z]+=/i, "inline handlers are blocked by default-src 'self'");
});
