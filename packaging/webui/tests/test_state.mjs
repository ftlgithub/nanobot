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
  FIELDS,
  applyModelDetection,
  applyModelFetch,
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
  formatDuration,
  formPayload,
  hostLine,
  initialUninstallView,
  initialView,
  logLineTone,
  logLinesModel,
  modelDetectRequest,
  needsDetect,
  nextScreen,
  paramsModel,
  parseComponents,
  parseUninstallComponents,
  progressModel,
  resultModel,
  screenOf,
  serializeComponents,
  serializeUninstallComponents,
  stepsModel,
  summaryModel,
  availability,
  uninstallChoiceModel,
  uninstallDetectModel,
  uninstallFormPayload,
  uninstallInstalled,
  uninstallOptionsModel,
  uninstallResultModel,
  uninstallSummaryModel,
  uninstallTargets,
} from "../app/state.js";

const APP_DIR = join(dirname(fileURLToPath(import.meta.url)), "..", "app");

const COMPONENTS = [
  { id: "main", ok: true, reason: "" },
  { id: "extras", ok: true, reason: "" },
  { id: "tts", ok: true, reason: "" },
  { id: "asr", ok: false, reason: "ASR 需要 docker" },
];

function makeState({
  items = [],
  components = COMPONENTS,
  form = {},
  validation = {},
  screen = "detect",
  task = null,
  defaults = {},
  model = null,
} = {}) {
  const state = { mode: "install", screen, form, detect: { items, components }, defaults, validation, task };
  if (model) state.model = model;
  return state;
}

const DEFAULTS = {
  prefix: "/home/installer/dct-ai",
  data_dir: "/home/installer/dct-ai/data",
  gw_port: "18790",
  ws_port: "8765",
  tts_dir: "/opt/nanobot-tts-linux-x64-metax-v0.4.2",
  tts_port: "8081",
  tts_host: "127.0.0.1",
  asr_dir: "/opt/nanobot-asr-linux-x64-metax-v0.4.2",
  asr_model_dir: "/data/models/Qwen3-ASR-0.6B",
  asr_gpu: "1",
  asr_port: "9100",
  resident_mode: "manual",
};

function makeView({ selected = ["main", "tts", "asr"], values = {}, validated = true, pending = null } = {}) {
  return { screen: "params", selected, values, validated, pending };
}

// Shape of GET /api/state's model object, as the server (ticket 04) holds it.
function makeModelState(overrides = {}) {
  return {
    api_base: "",
    provider: "",
    preset: "",
    model: "",
    has_api_key: false,
    source: "",
    models: [],
    selected: "",
    status: "idle",
    message: "",
    existing_model: "",
    ...overrides,
  };
}

function modelCardOf(state, view = makeView({ selected: ["main"], values: {} })) {
  return paramsModel(state, view).cards.find((card) => card.id === "model");
}

function modelField(card, name) {
  return card.fields.find((field) => field.name === name);
}

const UNINSTALL_TARGETS = {
  prefix: "/root/dct-ai",
  data_dir: "/opt/nanobot-data",
  tts_dir: "/opt/nanobot-tts",
  stt_dir: "/opt/nanobot-stt",
  asr_dir: "/opt/nanobot-asr",
  pm2: { gateway: "nanobot-gateway", tts: "nanobot-tts", stt: "nanobot-stt" },
  units: {
    gateway: "nanobot-gateway.service",
    tts: "nanobot-tts.service",
    stt: "nanobot-stt.service",
  },
  container: "qwen3-asr",
};

const UNINSTALL_DETECT = [
  { id: "gateway", ok: true, reason: "" },
  { id: "tts", ok: true, reason: "" },
  { id: "stt", ok: false, reason: "already_ready" },
  { id: "asr", ok: true, reason: "" },
];

function makeUninstallState({
  components = UNINSTALL_DETECT,
  form = { components: "gateway,tts,asr", purge: false, purge_data: false, data_confirm: false },
  screen = "detect",
  task = null,
  targets = UNINSTALL_TARGETS,
} = {}) {
  return {
    mode: "uninstall",
    screen,
    form: {},
    detect: { items: [], components },
    validation: {},
    uninstall: { form, targets },
    task,
  };
}

function makeUninstallView({
  screen = "options",
  selected = ["gateway", "tts", "asr"],
  purge = false,
  purge_data = false,
  data_confirm = false,
} = {}) {
  return { screen, selected, purge, purge_data, data_confirm, values: {}, pending: null, validated: true };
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
      { id: "gpu", label: "显卡", value: "未检测到显卡（仅可安装主程序）", state: "blocked", reason: "仅可安装主程序" },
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

test("voice unpack hints show as warnings and stay on installable component descriptions", () => {
  const state = makeState({
    items: [
      { id: "tts", label: "TTS 语音包", value: "需先将交付包 voice/nanobot-tts-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/", state: "warn", reason: "仅测 main+extras 时可不勾选" },
      { id: "asr", label: "ASR 语音包", value: "需先将交付包 voice/nanobot-asr-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/", state: "warn", reason: "仅测 main+extras 时可不勾选" },
    ],
  });
  const model = detectModel(state);
  assert.equal(model.items.length, 2);
  assert.equal(model.items[0].state, "warn");
  assert.deepEqual(model.items[0].pill, { tone: "warn", text: "⚠ 警告" });
  assert.match(model.items[0].value, /解压到 \/opt\//);
  assert.match(model.items[0].reason, /仅测 main\+extras 时可不勾选/);
  const available = makeState({
    components: COMPONENTS.map((entry) => ({ ...entry, ok: true, reason: "" })),
  });
  const choices = choiceModel(available, ["main", "tts", "asr"]);
  assert.match(choices.find((choice) => choice.id === "tts").desc, /需先解压 voice\/ 包到 \/opt\//);
  assert.match(choices.find((choice) => choice.id === "asr").desc, /需先解压 voice\/ 包到 \/opt\//);
  assert.equal(choices.find((choice) => choice.id === "tts").tag.tone, "ok");
  assert.equal(choices.find((choice) => choice.id === "asr").tag.tone, "ok");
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
    desc: "Qwen3-ASR-0.6B · vLLM · GPU1 · 需先解压 voice/ 包到 /opt/",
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
    { label: "模型", value: "未配置模型" },
    { label: "端口", value: "18790 / 8765 / 8081", mono: true },
    { label: "常驻", value: "PM2（隔离）" },
    { label: "局域网", value: "TTS 开放 · 网关关闭并还原" },
  ]);
  assert.equal(summary.note, "只操作本栈应用，不影响主机上其他 PM2 应用。");
});

test("summary shows defaults instead of inventing values, and updates per checkbox", () => {
  const state = makeState();
  const empty = summaryModel(state, makeView({ selected: ["main"], values: {} }));
  assert.deepEqual(empty.rows.map((row) => row.value), ["主程序", "默认", "未配置模型", "默认", "默认", "网关保持现状"]);
  const ttsOnly = summaryModel(state, makeView({ selected: ["main", "tts", "asr"], values: { tts_port: "9001" } }));
  assert.equal(ttsOnly.rows.find((row) => row.label === "端口").value, "9001");
  assert.equal(ttsOnly.rows.find((row) => row.label === "组件").value, "主程序、TTS");
});

test("confirm card numbers every fact, including the data directory", () => {
  const confirm = confirmModel(makeState(), makeView({ selected: ["main"], values: { prefix: "/srv/dct", data_dir: "/srv/dct/data" } }));
  assert.deepEqual(confirm.rows.map((row) => row.index), ["1", "2", "3", "4", "5", "6", "7"]);
  assert.deepEqual(confirm.rows.filter((row) => row.label === "数据目录").map((row) => row.value), ["/srv/dct/data"]);
  assert.match(confirm.note, /dump\.pm2/);
});

test("initialView prefills current-user path and port defaults; overrides win", () => {
  const state = makeState({ screen: "params", defaults: DEFAULTS });
  const view = initialView(state);
  assert.equal(view.screen, "params");
  assert.equal(view.values.prefix, "/home/installer/dct-ai");
  assert.equal(view.values.data_dir, "/home/installer/dct-ai/data");
  assert.equal(view.values.gw_port, "18790");
  assert.equal(view.values.ws_port, "8765");
  assert.equal(view.values.tts_port, "8081");
  assert.equal(view.values.tts_host, "127.0.0.1");
  assert.equal(view.values.asr_port, "9100");
  assert.equal(view.values.asr_gpu, "1");
  assert.equal(view.values.resident_mode, "manual");
  // A saved form override wins; missing fields still come from defaults.
  const overridden = initialView(
    makeState({
      screen: "params",
      defaults: DEFAULTS,
      form: { prefix: "/srv/custom", gw_port: "18888" },
    }),
  );
  assert.equal(overridden.values.prefix, "/srv/custom");
  assert.equal(overridden.values.gw_port, "18888");
  assert.equal(overridden.values.ws_port, "8765");
  assert.equal(overridden.values.tts_port, "8081");
  // No defaults: existing fallback behavior is unchanged.
  assert.deepEqual(initialView(makeState({ screen: "params" })).values, {});
});

test("summary shows effective defaults when fields are blank and user changes override", () => {
  const state = makeState({ defaults: DEFAULTS });
  const cleared = summaryModel(
    state,
    makeView({ selected: ["main"], values: { prefix: "", gw_port: "", ws_port: "" } }),
  );
  assert.equal(cleared.rows.find((row) => row.label === "安装目录").value, "/home/installer/dct-ai");
  assert.equal(cleared.rows.find((row) => row.label === "端口").value, "18790 / 8765");
  assert.equal(cleared.rows.find((row) => row.label === "常驻").value, "手工");
  assert.deepEqual(formPayload(state, makeView({ selected: ["main"], values: { prefix: "", gw_port: "" } })), {
    components: "main",
  });
  const changed = confirmModel(
    state,
    makeView({ selected: ["main"], values: { prefix: "/srv/new", gw_port: "18888", ws_port: "8765" } }),
  );
  assert.equal(changed.rows.find((row) => row.label === "安装目录").value, "/srv/new");
  assert.equal(changed.rows.find((row) => row.label === "端口").value, "18888 / 8765");
});

test("params model marks path fields for the directory picker", () => {
  const model = paramsModel(makeState({ defaults: DEFAULTS }), makeView({ selected: ["main"], values: {} }));
  const field = (name) => model.cards.flatMap((card) => card.fields).find((entry) => entry.name === name);
  assert.equal(field("prefix").path, true);
  assert.equal(field("data_dir").path, true);
  assert.equal(field("tts_dir").path, true);
  assert.equal(field("asr_dir").path, true);
  assert.equal(field("asr_model_dir").path, true);
  assert.equal(field("gw_port").path, false);
  assert.equal(field("prefix").value, "");
});

// ---------------------------------------------------------------- model config card

test("the model card sits between main and voice, only for the main component", () => {
  assert.deepEqual(
    FIELDS.filter((field) => field.card === "model").map((field) => [field.name, field.type]),
    [
      ["model_api_base", "text"],
      ["model_api_key", "password"],
      ["model_id", "text"],
    ],
  );
  const withMain = paramsModel(makeState(), makeView({ selected: ["main"], values: {} }));
  assert.deepEqual(withMain.cards.map((card) => card.id), ["main", "model", "voice"]);
  assert.equal(withMain.cards[1].title, "模型配置");
  assert.deepEqual(
    withMain.cards[1].fields.map((field) => [field.name, field.type]),
    [
      ["model_api_base", "text"],
      ["model_api_key", "password"],
      ["model_id", "text"],
    ],
  );
  const voiceOnly = paramsModel(makeState(), makeView({ selected: ["tts"], values: {} }));
  assert.deepEqual(voiceOnly.cards.map((card) => card.id), ["main", "voice"]);
});

test("a fetched model list becomes a select with the existing default chosen", () => {
  const state = makeState({
    model: makeModelState({
      status: "ok",
      models: ["qwen3-8b", "qwen3-32b"],
      selected: "qwen3-32b",
      message: "已获取 2 个模型",
    }),
  });
  const card = modelCardOf(
    state,
    makeView({ selected: ["main"], values: { model_api_base: "http://10.0.0.10:8000/v1", model_id: "qwen3-32b" } }),
  );
  const pick = modelField(card, "model_id");
  assert.equal(pick.type, "select");
  assert.deepEqual(pick.options.map((option) => option.value), ["qwen3-8b", "qwen3-32b"]);
  assert.equal(pick.value, "qwen3-32b");
  assert.deepEqual(card.status, { tone: "ok", text: "已获取 2 个模型" });
  assert.equal(card.busy, false);
  assert.equal(card.fetchLabel, "获取模型列表");
  assert.equal(card.note, "");
  const missingDefault = modelCardOf(
    state,
    makeView({ selected: ["main"], values: { model_id: "gone" } }),
  );
  assert.equal(modelField(missingDefault, "model_id").value, "qwen3-8b");
});

test("a failed fetch falls back to manual entry with the Chinese reason", () => {
  const state = makeState({
    model: makeModelState({ status: "error", message: "连接失败，请检查模型服务 URL" }),
  });
  const card = modelCardOf(state, makeView({ selected: ["main"], values: { model_id: "manual-model" } }));
  const pick = modelField(card, "model_id");
  assert.equal(pick.type, "text");
  assert.equal(pick.value, "manual-model");
  assert.deepEqual(card.status, { tone: "err", text: "连接失败，请检查模型服务 URL" });
  assert.match(card.note, /手动填写模型名/);
  assert.match(card.note, /不影响继续安装/);
});

test("an empty model list keeps manual entry and says the service returned nothing", () => {
  const state = makeState({ model: makeModelState({ status: "ok", models: [], message: "已获取 0 个模型" }) });
  const card = modelCardOf(state, makeView({ selected: ["main"], values: {} }));
  assert.equal(modelField(card, "model_id").type, "text");
  assert.deepEqual(card.status, { tone: "plain", text: "服务未返回模型" });
  assert.match(card.note, /手动填写模型名/);
});

test("the model card shows loading, the detected source and the configured key hint", () => {
  const state = makeState({
    model: makeModelState({ status: "not_found", message: "未检测到已有模型配置", source: "/srv/data/config.json", has_api_key: true }),
  });
  const view = makeView({ selected: ["main"], values: {} });
  view.model = { ...initialView(state).model, loading: true };
  const loading = modelCardOf(state, view);
  assert.equal(loading.fetchLabel, "获取中…");
  assert.equal(loading.busy, true);
  assert.deepEqual(loading.status, { tone: "info", text: "获取中…" });
  assert.equal(loading.keyHint, "已配置，留空保留");
  assert.equal(modelField(loading, "model_api_key").value, "");

  const idle = modelCardOf(state, makeView({ selected: ["main"], values: {} }));
  assert.deepEqual(idle.status, { tone: "plain", text: "未检测到已有模型配置" });
  assert.equal(idle.source, "来自已有配置：/srv/data/config.json");
  const plain = modelCardOf(makeState(), makeView({ selected: ["main"], values: {} }));
  assert.deepEqual(plain.status, { tone: "plain", text: "未配置模型" });
  assert.equal(plain.keyHint, "");
});

test("summary and confirm list the configured model and its URL", () => {
  const state = makeState({
    model: makeModelState({ provider: "custom-10-0-0-10", model: "qwen3-8b", preset: "qwen3-8b" }),
  });
  const view = makeView({
    selected: ["main"],
    values: { model_api_base: "http://10.0.0.10:8000/v1", model_id: "qwen3-8b" },
  });
  assert.deepEqual(summaryModel(state, view).rows.find((row) => row.label === "模型"), {
    label: "模型",
    value: "custom-10-0-0-10 / qwen3-8b · http://10.0.0.10:8000/v1",
    mono: true,
  });
  const confirm = confirmModel(state, view);
  assert.equal(confirm.rows.find((row) => row.label === "模型").value, "custom-10-0-0-10 / qwen3-8b · http://10.0.0.10:8000/v1");
  const manual = summaryModel(
    makeState(),
    makeView({ selected: ["main"], values: { model_api_base: "http://h/v1", model_id: "hand-typed" } }),
  );
  assert.deepEqual(manual.rows.find((row) => row.label === "模型"), {
    label: "模型",
    value: "hand-typed · http://h/v1",
    mono: true,
  });
  const unset = summaryModel(makeState(), makeView({ selected: ["main"], values: {} }));
  assert.deepEqual(unset.rows.find((row) => row.label === "模型"), { label: "模型", value: "未配置模型" });
  const noMain = summaryModel(makeState(), makeView({ selected: ["tts"], values: { model_id: "m" } }));
  assert.equal(noMain.rows.some((row) => row.label === "模型"), false);
});

test("an unconfigured model never blocks the params or confirm step", () => {
  const state = makeState({
    defaults: DEFAULTS,
    model: makeModelState({ status: "not_found", message: "未检测到已有模型配置" }),
  });
  const params = makeView({ selected: ["main"], values: {}, validated: true });
  assert.deepEqual(fieldErrors(state, params.selected), {});
  assert.equal(canContinue("params", state, params), true);
  const summary = { ...params, screen: "summary" };
  assert.equal(canStart({ ...state, screen: "summary" }, summary), true);
});

test("the model fields ride along in the form payload but the key never does", () => {
  const state = makeState({ defaults: { ...DEFAULTS, model_api_key: "sk-leak" } });
  const view = makeView({
    selected: ["main"],
    values: { model_api_base: "http://h/v1", model_id: "qwen3-8b", model_api_key: "sk-leak" },
  });
  const payload = formPayload(state, view);
  assert.equal(payload.model_api_base, "http://h/v1");
  assert.equal(payload.model_id, "qwen3-8b");
  assert.equal("model_api_key" in payload, false);
  assert.equal(JSON.stringify(payload).includes("sk-leak"), false);
});

test("restored view carries URL, list, selection and status but never a key", () => {
  const state = makeState({
    screen: "params",
    defaults: { ...DEFAULTS, model_api_key: "sk-leak" },
    model: makeModelState({
      status: "ok",
      api_base: "http://h/v1",
      model: "m1",
      selected: "m2",
      models: ["m1", "m2"],
      source: "/srv/data/config.json",
      has_api_key: true,
    }),
  });
  const view = initialView(state);
  assert.equal(view.values.model_api_base, "http://h/v1");
  assert.equal(view.values.model_id, "m2");
  assert.equal("model_api_key" in view.values, false);
  assert.equal(JSON.stringify(view.values).includes("sk-leak"), false);
  assert.deepEqual(view.model.models, ["m1", "m2"]);
  assert.equal(view.model.status, "ok");
  assert.equal(view.model.hasApiKey, true);
  assert.equal(view.modelTouched, false);
});

test("detect is requested once per data directory until the user edits model fields", () => {
  const state = makeState({ defaults: DEFAULTS });
  const fresh = initialView(state);
  fresh.screen = "params";
  assert.deepEqual(modelDetectRequest(state, fresh), { data_dir: "/home/installer/dct-ai/data" });
  assert.equal(modelDetectRequest(state, { ...fresh, modelTouched: true }), null);
  const restored = { ...fresh, model: { ...fresh.model, status: "ok", models: ["m1"] } };
  assert.equal(modelDetectRequest(state, restored), null);
  assert.deepEqual(modelDetectRequest(state, restored, { force: true }), { data_dir: "/home/installer/dct-ai/data" });
  assert.equal(modelDetectRequest(state, { ...fresh, selected: ["tts"] }), null);
  assert.equal(modelDetectRequest(state, { ...fresh, values: {} }), null);
  assert.equal(modelDetectRequest(state, { ...fresh, screen: "select" }), null);
});

test("detection fills URL, models and selection unless the user already typed", () => {
  const view = { ...makeView({ selected: ["main"], values: { data_dir: "/srv/data" } }), model: { status: "idle", models: [] }, modelTouched: false };
  const detected = applyModelDetection(view, {
    found: true,
    source: "/srv/data/config.json",
    api_base: "http://h/v1",
    provider: "custom-h",
    preset: "qwen3-8b",
    model: "m2",
    has_api_key: true,
    models: ["m1", "m2"],
    selected: "m2",
    status: "ok",
    message: "已获取 2 个模型",
  });
  assert.equal(detected.values.model_api_base, "http://h/v1");
  assert.equal(detected.values.model_id, "m2");
  assert.equal(detected.model.status, "ok");
  assert.deepEqual(detected.model.models, ["m1", "m2"]);
  assert.equal(detected.model.provider, "custom-h");
  assert.equal(detected.model.source, "/srv/data/config.json");
  assert.equal(detected.model.hasApiKey, true);
  assert.equal(detected.model.loading, false);
  const touched = {
    ...view,
    modelTouched: true,
    values: { ...view.values, model_api_base: "http://mine/v1", model_id: "mine" },
  };
  const kept = applyModelDetection(touched, { found: true, api_base: "http://h/v1", models: ["m1"], selected: "m1", status: "ok" });
  assert.equal(kept.values.model_api_base, "http://mine/v1");
  assert.equal(kept.values.model_id, "mine");
  assert.deepEqual(kept.model.models, ["m1"]);
});

test("a fetch keeps the manual name on failure and replaces it on success", () => {
  const view = {
    ...makeView({ selected: ["main"], values: { model_api_base: "http://h/v1", model_id: "manual" } }),
    model: { status: "idle", models: [], hasApiKey: false },
  };
  const failed = applyModelFetch(view, {
    models: [],
    selected: "",
    status: "error",
    message: "鉴权失败（401/403），请检查 API Key",
  });
  assert.equal(failed.values.model_id, "manual");
  assert.deepEqual(failed.model.models, []);
  assert.equal(failed.model.status, "error");
  assert.equal(failed.model.message, "鉴权失败（401/403），请检查 API Key");
  assert.equal(failed.model.loading, false);
  const ok = applyModelFetch(
    view,
    { models: ["m1", "m2"], selected: "m1", status: "ok", message: "已获取 2 个模型" },
    { hasApiKey: true },
  );
  assert.equal(ok.values.model_id, "m1");
  assert.deepEqual(ok.model.models, ["m1", "m2"]);
  assert.equal(ok.model.status, "ok");
  assert.equal(ok.model.message, "已获取 2 个模型");
  assert.equal(ok.model.hasApiKey, true);
});

test("result model reports the written provider and model, or the missing one", () => {
  const configured = resultModel({
    ...makeState(),
    task: {
      status: "succeeded",
      exit_code: 0,
      steps: [],
      result: {
        exit_code: 0,
        model: {
          configured: true,
          provider: "custom-h",
          preset: "m1",
          model: "m1",
          api_base: "http://h/v1",
          config_path: "/srv/data/config.json",
        },
      },
    },
  });
  assert.equal(configured.model.configured, true);
  assert.equal(configured.model.text, "custom-h / m1");
  assert.deepEqual(
    configured.model.rows.map((row) => [row.label, row.value]),
    [
      ["provider", "custom-h"],
      ["model", "m1"],
      ["URL", "http://h/v1"],
      ["配置文件", "/srv/data/config.json"],
    ],
  );
  assert.deepEqual(configured.model.pill, { tone: "ok", text: "已配置" });
  const missing = resultModel({
    ...makeState(),
    task: {
      status: "succeeded",
      exit_code: 0,
      steps: [],
      result: { exit_code: 0, model: { configured: false, provider: "", preset: "", model: "", api_base: "", config_path: "" } },
    },
  });
  assert.equal(missing.model.configured, false);
  assert.equal(missing.model.text, "未配置模型");
  assert.deepEqual(missing.model.pill, { tone: "warn", text: "⚠ 未配置模型" });
  assert.deepEqual(missing.model.rows, []);
});

test("directory picker model lists subdirectories, parent and current choice", () => {
  const model = dirListModel({
    path: "/home/installer",
    parent: "/home",
    home: "/home/installer",
    dirs: [
      { name: "docs", path: "/home/installer/docs" },
      { name: "more", path: "/home/installer/more" },
      { bad: true },
    ],
  });
  assert.equal(model.path, "/home/installer");
  assert.equal(model.home, "/home/installer");
  assert.equal(model.empty, false);
  assert.deepEqual(model.dirs, [
    { name: "docs", path: "/home/installer/docs" },
    { name: "more", path: "/home/installer/more" },
  ]);
  assert.equal(dirUpTarget(model), "/home");
  assert.equal(dirChoicePath(model), "/home/installer");
  const root = dirListModel({ path: "/", parent: "/", home: "/home/installer", dirs: [] });
  assert.equal(root.parent, null);
  assert.equal(root.empty, true);
  assert.equal(dirUpTarget(root), null);
  assert.equal(dirUpTarget(dirListModel({ path: "/home/installer", parent: "/home/installer" })), null);
  assert.equal(dirChoicePath(dirListModel({})), "");
  assert.equal(dirChoicePath(null), "");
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
  assert.equal(
    model.cards.find((card) => card.id === "voice").fields.find((field) => field.name === "tts_dir").full,
    true,
  );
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

// ---------------------------------------------------------------- uninstall mode

test("uninstall mode swaps the six-step bar and pre-task navigation", () => {
  const state = makeUninstallState({ screen: "options" });
  const steps = stepsModel("options", state);
  assert.deepEqual(
    steps.map((step) => step.label),
    ["1 检测", "2 清单", "3 选项", "4 确认", "5 执行", "6 结果"],
  );
  assert.deepEqual(steps.filter((step) => step.on).map((step) => step.id), ["options"]);
  assert.deepEqual(steps.filter((step) => step.disabled).map((step) => step.id), ["progress", "result"]);
  assert.equal(canNavigate("options", state), true);
  assert.equal(canNavigate("params", state), false);
  const active = { ...state, task: { status: "running", steps: [], progress: {} } };
  assert.equal(screenOf(active), "progress");
  assert.deepEqual(
    stepsModel("progress", active).filter((step) => !step.disabled).map((step) => step.id),
    ["progress"],
  );
  const finished = { ...state, task: { status: "failed", steps: [], progress: {} } };
  assert.equal(screenOf(finished), "result");
  assert.equal(canNavigate("summary", active), false);
  assert.equal(canNavigate("result", finished), true);
});

test("uninstall detection shows installed and missing rows with real targets", () => {
  const model = uninstallDetectModel(makeUninstallState());
  assert.deepEqual(
    model.rows.map((row) => [row.id, row.pill]),
    [
      ["gateway", { tone: "ok", text: "已安装" }],
      ["tts", { tone: "ok", text: "已安装" }],
      ["stt", { tone: "plain", text: "未检测到" }],
      ["asr", { tone: "ok", text: "已安装" }],
    ],
  );
  assert.match(model.rows[0].value, /nanobot-gateway/);
  assert.match(model.rows[1].value, /\/opt\/nanobot-tts/);
  assert.match(model.rows[3].value, /qwen3-asr/);
  assert.deepEqual(model.installed, ["gateway", "tts", "asr"]);
  assert.equal(model.empty, false);
  const none = uninstallDetectModel(
    makeUninstallState({
      components: ["gateway", "tts", "stt", "asr"].map((id) => ({ id, ok: false, reason: "already_ready" })),
      form: { components: "" },
    }),
  );
  assert.equal(none.empty, true);
  assert.equal(none.rows.every((row) => row.pill.text === "未检测到"), true);
  assert.equal(needsDetect(makeUninstallState()), false);
  assert.equal(needsDetect({ ...makeUninstallState(), detect: { items: [], components: [] } }), true);
  assert.deepEqual(uninstallInstalled(makeUninstallState()), ["gateway", "tts", "asr"]);
  assert.deepEqual(uninstallTargets(makeUninstallState()).units.tts, "nanobot-tts.service");
});

test("uninstall checklist defaults to all installed and uninstalled rows stay disabled", () => {
  const state = makeUninstallState({ screen: "select" });
  const view = initialUninstallView(state);
  assert.equal(view.screen, "select");
  assert.deepEqual(view.selected, ["gateway", "tts", "asr"]);
  assert.equal(view.purge, false);
  const choices = uninstallChoiceModel(state, view.selected);
  const stt = choices.find((choice) => choice.id === "stt");
  assert.equal(stt.disabled, true);
  assert.equal(stt.checked, false);
  assert.deepEqual(stt.tag, { tone: "plain", text: "未安装" });
  assert.equal(choices.find((choice) => choice.id === "gateway").checked, true);
  assert.equal(choices.find((choice) => choice.id === "gateway").tag.tone, "ok");
  assert.deepEqual(parseUninstallComponents("stt,gateway,gateway,zzz"), ["gateway", "stt"]);
  assert.equal(serializeUninstallComponents(["asr", "gateway"]), "gateway,asr");
  const restored = initialUninstallView({
    ...state,
    uninstall: { ...state.uninstall, form: { ...state.uninstall.form, components: "tts" } },
  });
  assert.deepEqual(restored.selected, ["tts"]);
  assert.equal(canContinue("select", state, { ...view, selected: [] }), false);
  assert.equal(canContinue("select", state, { ...view, selected: ["gateway"] }), true);
  assert.deepEqual(
    uninstallFormPayload({ selected: ["gateway"], purge: true, purge_data: false, data_confirm: false }),
    { components: "gateway", purge: true, purge_data: false, data_confirm: false },
  );
});

test("uninstall options default off and data deletion requires second confirmation", () => {
  const state = makeUninstallState({ screen: "options" });
  const view = initialUninstallView(state);
  assert.equal(view.purge, false);
  assert.equal(view.purge_data, false);
  assert.equal(canContinue("options", state, view), true);
  const asking = { ...view, purge_data: true };
  assert.equal(canContinue("options", state, asking), false);
  const confirmed = { ...asking, data_confirm: true };
  assert.equal(canContinue("options", state, confirmed), true);
  const model = uninstallOptionsModel(state, asking);
  assert.equal(model.purgeData, true);
  assert.equal(model.dataConfirm, false);
  assert.equal(model.dataPath, "/opt/nanobot-data");
  assert.equal(model.dirsText, "/root/dct-ai、/opt/nanobot-tts、/opt/nanobot-asr");
  assert.match(model.hint, /同名但不属于本栈/);
  assert.equal(canStart(state, { ...confirmed, screen: "summary" }), true);
  assert.equal(canStart(state, { ...asking, screen: "summary" }), false);
});

test("uninstall summary lists PM2 apps, systemd units, container and directories", () => {
  const state = makeUninstallState();
  const view = makeUninstallView({ screen: "summary", purge: true });
  const model = uninstallSummaryModel(state, view);
  assert.deepEqual(
    model.rows.map((row) => [row.label, row.value]),
    [
      ["停止并移除 PM2 应用", "nanobot-gateway、nanobot-tts"],
      ["移除 systemd 单元", "nanobot-gateway.service、nanobot-tts.service"],
      ["删除 ASR 容器", "qwen3-asr（保留镜像）"],
      ["删除程序目录", "/root/dct-ai、/opt/nanobot-tts、/opt/nanobot-asr"],
    ],
  );
  assert.match(model.note, /不会改动其他 PM2 应用/);
  const ttsKept = uninstallSummaryModel(state, { ...view, selected: ["gateway", "asr"] });
  assert.equal(ttsKept.rows.find((row) => row.label === "停止并移除 PM2 应用").value, "nanobot-gateway");
  assert.equal(ttsKept.rows.some((row) => row.value.includes("nanobot-tts")), false);
  const withData = uninstallSummaryModel(state, {
    ...view,
    purge: true,
    purge_data: true,
    data_confirm: true,
  });
  assert.deepEqual(withData.rows.at(-1), {
    label: "删除数据目录",
    value: "/opt/nanobot-data（已二次确认）",
    mono: true,
    index: String(withData.rows.length),
  });
  const nested = makeUninstallState({
    targets: { ...UNINSTALL_TARGETS, data_dir: "/root/dct-ai/data" },
  });
  const nestedView = makeUninstallView({ screen: "summary", selected: ["gateway"], purge: true });
  const nestedModel = uninstallSummaryModel(nested, nestedView);
  assert.equal(nestedModel.rows.some((row) => row.label === "删除程序目录"), false);
  assert.match(nestedModel.note, /安装目录 \/root\/dct-ai 保留/);
  const nestedPurging = uninstallSummaryModel(nested, {
    ...nestedView,
    purge_data: true,
    data_confirm: true,
  });
  assert.equal(
    nestedPurging.rows.some((row) => row.label === "删除程序目录" && row.value.includes("/root/dct-ai")),
    true,
  );
});

test("uninstall aside follows selection and options", () => {
  const state = makeUninstallState();
  const view = makeUninstallView({ selected: ["gateway", "asr"], purge: false });
  const aside = summaryModel(state, view);
  assert.deepEqual(
    aside.rows.map((row) => [row.label, row.value]),
    [
      ["组件", "网关、ASR"],
      ["程序文件", "保留"],
      ["数据目录", "保留"],
      ["影响范围", "仅本栈应用"],
    ],
  );
  assert.match(aside.note, /不会改动其他 PM2 应用/);
  const changed = summaryModel(state, { ...view, purge: true, purge_data: true });
  assert.equal(changed.rows.find((row) => row.label === "程序文件").value, "删除");
  assert.equal(changed.rows.find((row) => row.label === "数据目录").value, "删除");
});

test("uninstall result separates deleted, kept and failed rows", () => {
  const state = makeUninstallState({
    form: { components: "gateway,tts,asr", purge: true, purge_data: false, data_confirm: false },
    task: {
      id: "task-1",
      kind: "uninstall",
      status: "failed",
      exit_code: 1,
      steps: [
        {
          id: "uninstall_gateway",
          title: "卸载网关",
          detail: "停止守护进程，移除 PM2 应用 nanobot-gateway 与 systemd 单元",
          state: "done",
          duration_ms: 100,
        },
        { id: "uninstall_tts", title: "卸载 TTS", detail: "nanobot-tts", state: "failed", duration_ms: 50 },
        { id: "uninstall_asr", title: "卸载 ASR", detail: "容器 qwen3-asr", state: "done", duration_ms: 80 },
        { id: "purge", title: "清理程序文件", detail: "程序目录", state: "done", duration_ms: 20 },
      ],
      result: { exit_code: 1, kept: ["uninstall_stt"], failed: ["uninstall_tts"] },
    },
  });
  const model = resultModel(state);
  assert.equal(model.title, "卸载完成（1 项失败）");
  assert.match(model.lede, /退出码 1/);
  assert.deepEqual(
    model.rows.map((row) => [row.id, row.status, row.pill.text]),
    [
      ["gateway", "deleted", "已删除"],
      ["tts", "failed", "失败"],
      ["stt", "kept", "保留"],
      ["asr", "deleted", "已删除"],
      ["purge", "deleted", "已删除"],
    ],
  );
  assert.equal(model.rows[2].value, "未安装");
  const succeededTask = {
    ...state.task,
    status: "succeeded",
    exit_code: 0,
    steps: state.task.steps.filter((step) => step.id !== "uninstall_tts"),
    result: { exit_code: 0, kept: ["uninstall_stt"], failed: [] },
  };
  const ok = resultModel({ ...state, task: succeededTask });
  assert.equal(ok.title, "卸载完成");
  assert.match(ok.lede, /退出码 0/);
  assert.equal(ok.succeeded, true);
  const keptByChoice = resultModel({
    ...state,
    uninstall: { ...state.uninstall, form: { ...state.uninstall.form, components: "gateway,asr" } },
    task: { ...succeededTask, steps: succeededTask.steps.filter((step) => !step.id.includes("tts")) },
  });
  const ttsRow = keptByChoice.rows.find((row) => row.id === "tts");
  assert.equal(ttsRow.status, "kept");
  assert.equal(ttsRow.value, "按选择保留");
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

function findNodes(root, predicate, found = []) {
  if (predicate(root)) found.push(root);
  for (const child of root.children) findNodes(child, predicate, found);
  return found;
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
    confirm: globalThis.confirm,
    setTimeout: globalThis.setTimeout,
  };
  const timers = new Set();
  globalThis.document = document;
  globalThis.Node = FakeNode;
  globalThis.location = { hostname: "127.0.0.1" };
  globalThis.setTimeout = (fn, delay, ...args) => {
    const handle = globals.setTimeout(() => {
      timers.delete(handle);
      fn(...args);
    }, delay);
    timers.add(handle);
    return handle;
  };
  globalThis.fetch = async (path, fetchOptions = {}) => {
    const record = {
      path,
      method: fetchOptions.method || "GET",
      body: fetchOptions.body ? JSON.parse(fetchOptions.body) : null,
    };
    requests.push(record);
    if (handlers.fetch) return handlers.fetch(record, requests);
    if (path === "/api/state") return jsonResponse(200, state);
    return validateHandler(record, requests);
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
    for (const handle of timers) clearTimeout(handle);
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

test("uninstall options gate data deletion until confirmed and persist choices", async () => {
  const state = makeUninstallState({ screen: "options" });
  await withApp(
    state,
    (record) => {
      if (record.path === "/api/form") return jsonResponse(200, { ok: true });
      throw new Error(`unexpected request: ${record.path}`);
    },
    async (app, requests) => {
      const input = (opt) =>
        findNode(
          app.findById("screens"),
          (node) => node.tagName === "INPUT" && node.getAttribute("data-opt") === opt,
        );
      assert.equal(app.nextButton().disabled, false);
      assert.equal(input("data_confirm").disabled, true);
      const dataBox = input("purge_data");
      dataBox.checked = true;
      dataBox.dispatch("change");
      await flush();
      await flush();
      assert.equal(requests.at(-1).path, "/api/form");
      assert.deepEqual(requests.at(-1).body, {
        components: "gateway,tts,asr",
        purge: true,
        purge_data: true,
        data_confirm: false,
      });
      assert.equal(app.nextButton().disabled, true);
      assert.equal(input("data_confirm").disabled, false);
      const confirmBox = input("data_confirm");
      confirmBox.checked = true;
      confirmBox.dispatch("change");
      await flush();
      await flush();
      assert.equal(requests.at(-1).body.data_confirm, true);
      assert.equal(requests.at(-1).body.purge, true);
      assert.equal(app.nextButton().disabled, false);
      const purgeBox = input("purge");
      purgeBox.checked = false;
      purgeBox.dispatch("change");
      await flush();
      await flush();
      assert.deepEqual(requests.at(-1).body, {
        components: "gateway,tts,asr",
        purge: false,
        purge_data: false,
        data_confirm: false,
      });
      assert.equal(app.nextButton().disabled, false);
    },
  );
});

test("mode switch asks for confirmation and loads the uninstall steps", async () => {
  const installState = makeState({ items: DETECT_ITEMS, screen: "params", form: { prefix: "/srv/dct" } });
  const emptyUninstall = {
    ...makeUninstallState({
      screen: "detect",
      form: { components: "", purge: false, purge_data: false, data_confirm: false },
    }),
    detect: { items: [], components: [] },
  };
  await withApp(
    installState,
    (record) => {
      if (record.path === "/api/mode") return jsonResponse(200, emptyUninstall);
      if (record.path === "/api/detect") {
        return jsonResponse(200, {
          rc: 0,
          items: [],
          components: UNINSTALL_DETECT,
          uninstall: {
            form: { components: "gateway,tts,asr", purge: false, purge_data: false, data_confirm: false },
          },
        });
      }
      throw new Error(`unexpected request: ${record.path}`);
    },
    async (app, requests) => {
      let allow = false;
      const asks = [];
      globalThis.confirm = (message) => {
        asks.push(message);
        return allow;
      };
      const stepsRoot = app.findById("steps");
      const modeButton = () =>
        findNode(stepsRoot, (node) => node.tagName === "BUTTON" && node.textContent === "卸载");
      modeButton().dispatch("click");
      await flush();
      assert.equal(asks.length, 1);
      assert.match(asks[0], /重置/);
      assert.equal(requests.some((request) => request.path === "/api/mode"), false);
      allow = true;
      modeButton().dispatch("click");
      await flush();
      await flush();
      await flush();
      assert.deepEqual(requests.find((request) => request.path === "/api/mode").body, {
        mode: "uninstall",
      });
      assert.equal(requests.some((request) => request.path === "/api/detect"), true);
      assert.deepEqual(
        stepsRoot.children.slice(1).map((node) => node.textContent),
        ["1 检测", "2 清单", "3 选项", "4 确认", "5 执行", "6 结果"],
      );
      assert.equal(stepsRoot.children[0].children[1].className, "on");
      const h1 = findNode(app.findById("screens"), (node) => node.tagName === "H1");
      assert.equal(h1.textContent, "卸载 · 检测已装组件");
      assert.match(app.findById("screens").textContent, /已安装/);
    },
  );
});

test("install progress screen renders step rows without a ReferenceError", async () => {
  const state = makeState({
    screen: "progress",
    task: {
      id: "task-1",
      status: "running",
      progress: { done: 1, total: 2, percent: 50 },
      elapsed_ms: 1200,
      steps: [
        { id: "main", title: "安装主程序", detail: "安装到 /srv/dct", state: "done", duration_ms: 1200 },
        { id: "config", title: "初始化配置", detail: "生成 config.json", state: "running", duration_ms: 0 },
      ],
    },
  });
  await withApp(
    state,
    () => {
      throw new Error("unexpected request");
    },
    async (app) => {
      const screens = app.findById("screens");
      const heading = findNode(screens, (node) => node.tagName === "H1");
      assert.equal(heading && heading.textContent, "正在安装");
      const steps = findNodes(screens, (node) => node.className === "step");
      assert.deepEqual(
        steps.map((step) => step.children[0].textContent),
        ["main", "config"],
      );
      assert.deepEqual(
        steps.map((step) => step.children[2].textContent),
        ["✔ 成功", "进行中"],
      );
      assert.match(screens.textContent, /50% · 已用时 1\.2 秒/);
    },
  );
});

test("uninstall progress screen renders step titles and failure actions without a ReferenceError", async () => {
  const state = makeUninstallState({
    screen: "progress",
    task: {
      id: "task-2",
      kind: "uninstall",
      status: "awaiting",
      progress: { done: 1, total: 3, percent: 40 },
      elapsed_ms: 900,
      failed_step: "uninstall_tts",
      steps: [
        { id: "uninstall_gateway", title: "卸载网关", detail: "停止守护进程", state: "done", duration_ms: 400 },
        { id: "uninstall_tts", title: "卸载 TTS", detail: "移除 nanobot-tts", state: "failed", duration_ms: 500 },
        { id: "uninstall_asr", title: "卸载 ASR", detail: "容器 qwen3-asr", state: "pending", duration_ms: 0 },
      ],
    },
  });
  await withApp(
    state,
    () => {
      throw new Error("unexpected request");
    },
    async (app) => {
      const screens = app.findById("screens");
      const heading = findNode(screens, (node) => node.tagName === "H1");
      assert.equal(heading && heading.textContent, "正在卸载");
      const steps = findNodes(screens, (node) => node.className === "step");
      assert.deepEqual(
        steps.map((step) => step.children[0].textContent),
        ["卸载网关", "卸载 TTS", "卸载 ASR"],
      );
      assert.match(screens.textContent, /步骤 uninstall_tts 执行失败/);
      const buttons = findNodes(screens, (node) => node.tagName === "BUTTON").map((node) => node.textContent);
      assert.deepEqual(buttons, ["重试该项", "跳过继续", "查看日志", "中止", "暂停自动滚动"]);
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

test("params screen prefills defaults and the directory picker lists and fills a path", async () => {
  const state = makeState({
    items: DETECT_ITEMS,
    screen: "params",
    defaults: DEFAULTS,
    form: { components: "main" },
  });
  await withApp(
    state,
    null,
    async (app, requests) => {
      assert.equal(app.findById("in-prefix").value, "/home/installer/dct-ai");
      assert.equal(app.findById("in-gw_port").value, "18790");
      assert.equal(app.findById("in-ws_port").value, "8765");
      const pickers = findNodes(
        app.screens(),
        (node) => node.tagName === "BUTTON" && node.textContent.trim() === "选择…",
      );
      assert.equal(pickers.length, 5);
      for (const label of ["prefix", "data_dir", "tts_dir", "asr_dir", "asr_model_dir"]) {
        const input = app.findById("in-" + label);
        assert.ok(input, `${label} input exists`);
      }
      pickers[0].dispatch("click");
      assert.equal(
        await waitFor(() => Boolean(findButton(app.screens(), "选择此目录"))),
        true,
        "directory picker dialog opens",
      );
      assert.equal(requests.some((request) => request.path === "/api/dirs"), true);
      const dirButton = findNode(
        app.screens(),
        (node) => node.tagName === "BUTTON" && node.textContent.includes("docs"),
      );
      assert.ok(dirButton, "picker renders subdirectory entries");
      dirButton.dispatch("click");
      assert.equal(
        await waitFor(() => app.screens().textContent.includes("/home/installer/docs")),
        true,
        "picker navigates into the chosen directory",
      );
      const choose = findButton(app.screens(), "选择此目录");
      choose.dispatch("click");
      assert.equal(
        await waitFor(() => app.findById("in-prefix").value === "/home/installer/docs"),
        true,
        "picker fills the input with the selected directory",
      );
      assert.equal(
        await waitFor(() => requests.some((request) => request.path === "/api/validate")),
        true,
        "choosing a directory triggers the existing validation",
      );
      const validate = requests.filter((request) => request.path === "/api/validate").at(-1);
      assert.equal(validate.body.prefix, "/home/installer/docs");
      assert.equal(findButton(app.screens(), "选择此目录"), null, "picker closes after choosing");
    },
    {
      fetch(record) {
        if (record.path === "/api/state") return jsonResponse(200, state);
        if (record.path === "/api/dirs") {
          return jsonResponse(200, {
            path: "/home/installer",
            parent: "/home",
            home: "/home/installer",
            dirs: [
              { name: "docs", path: "/home/installer/docs" },
              { name: "more", path: "/home/installer/more" },
            ],
          });
        }
        if (record.path === "/api/dirs?path=%2Fhome%2Finstaller%2Fdocs") {
          return jsonResponse(200, {
            path: "/home/installer/docs",
            parent: "/home/installer",
            home: "/home/installer",
            dirs: [],
          });
        }
        if (record.path === "/api/model-config/detect") {
          return jsonResponse(200, {
            found: false,
            source: "",
            api_base: "",
            model: "",
            models: [],
            selected: "",
            status: "not_found",
            message: "未检测到已有模型配置",
          });
        }
        if (record.path === "/api/validate") return jsonResponse(200, { fields: [] });
        throw new Error(`unexpected request: ${record.path}`);
      },
    },
  );
});

// ---------------------------------------------------------------- model card wiring

test("params renders the model card, fetches the list and keeps the key out of the page", async () => {
  const secret = "sk-secret-123";
  const state = makeState({
    items: DETECT_ITEMS,
    screen: "params",
    defaults: DEFAULTS,
    form: { components: "main" },
    model: makeModelState({ status: "idle" }),
  });
  await withApp(
    state,
    null,
    async (app, requests) => {
      const detect = () => requests.find((request) => request.path === "/api/model-config/detect");
      assert.equal(await waitFor(() => Boolean(detect())), true, "entering params auto-detects the model config");
      assert.deepEqual(detect().body, { data_dir: "/home/installer/dct-ai/data" });
      assert.equal(
        await waitFor(() => app.findById("in-model_api_base").value === "http://10.0.0.10:8000/v1"),
        true,
        "detect fills the URL",
      );
      assert.equal(findNode(app.screens(), (node) => node.tagName === "H2" && node.textContent === "模型配置") !== null, true);

      const keyInput = app.findById("in-model_api_key");
      assert.equal(keyInput.getAttribute("type"), "password");
      assert.equal(keyInput.getAttribute("value"), null, "the key is never an attribute");
      assert.equal(app.screens().textContent.includes("已配置，留空保留"), true);
      keyInput.value = secret;
      keyInput.dispatch("input");
      keyInput.dispatch("blur");
      assert.equal(
        await waitFor(() => requests.some((request) => request.path === "/api/form" && request.body.model_api_key === secret)),
        true,
        "the key is handed to the server only",
      );
      assert.equal(await waitFor(() => app.findById("in-model_api_key").value === ""), true, "the key input is cleared");

      const fetchButton = findButton(app.screens(), "获取模型列表");
      assert.ok(fetchButton, "fetch button exists");
      fetchButton.dispatch("click");
      assert.equal(
        await waitFor(() => requests.some((request) => request.path === "/api/model-config/fetch")),
        true,
        "the fetch endpoint is called",
      );
      const fetchRequest = requests.filter((request) => request.path === "/api/model-config/fetch").at(-1);
      assert.equal(fetchRequest.body.api_base, "http://10.0.0.10:8000/v1");

      const select = await waitFor(() => app.findById("in-model_id") && app.findById("in-model_id").tagName === "SELECT")
        ? app.findById("in-model_id")
        : null;
      assert.ok(select, "a fetched list becomes a select");
      assert.deepEqual(select.options.map((option) => option.value), ["qwen3-8b", "qwen3-32b"]);
      select.value = "qwen3-32b";
      select.dispatch("change");
      assert.match(app.summaryRow("模型"), /qwen3-32b/);

      assert.equal(app.screens().textContent.includes(secret), false, "no key in page text");
      assert.equal(app.summary().textContent.includes(secret), false, "no key in the summary");
      for (const node of findNodes(app.screens(), () => true)) {
        for (const [, value] of node.attrs) {
          assert.equal(value.includes(secret), false, `no key in the ${node.tagName} attributes`);
        }
      }
    },
    {
      fetch(record) {
        if (record.path === "/api/state") return jsonResponse(200, state);
        if (record.path === "/api/model-config/detect") {
          return jsonResponse(200, {
            found: true,
            source: "/home/installer/dct-ai/data/config.json",
            api_base: "http://10.0.0.10:8000/v1",
            provider: "custom-10-0-0-10",
            preset: "qwen3-8b",
            model: "qwen3-8b",
            has_api_key: true,
            models: ["qwen3-8b", "qwen3-32b"],
            selected: "qwen3-8b",
            status: "ok",
            message: "已获取 2 个模型",
          });
        }
        if (record.path === "/api/model-config/fetch") {
          return jsonResponse(200, {
            models: ["qwen3-8b", "qwen3-32b"],
            selected: "qwen3-8b",
            status: "ok",
            message: "已获取 2 个模型",
          });
        }
        if (record.path === "/api/form") return jsonResponse(200, { ok: true, form: {} });
        if (record.path === "/api/validate") return jsonResponse(200, { fields: [] });
        throw new Error(`unexpected request: ${record.path}`);
      },
    },
  );
});

test("a fetch clicked while the API key is still saving waits for that save", async () => {
  const secret = "sk-race-456";
  const state = makeState({
    items: DETECT_ITEMS,
    screen: "params",
    defaults: DEFAULTS,
    form: { components: "main" },
    model: makeModelState({ status: "idle" }),
  });
  await withApp(
    state,
    null,
    async (app, requests) => {
      assert.equal(
        await waitFor(() => app.findById("in-model_api_base").value === "http://h/v1"),
        true,
        "the auto-detection settles first",
      );
      const keyInput = app.findById("in-model_api_key");
      keyInput.value = secret;
      keyInput.dispatch("input");
      keyInput.dispatch("blur");
      findButton(app.screens(), "获取模型列表").dispatch("click");
      assert.equal(
        await waitFor(() => requests.some((request) => request.path === "/api/model-config/fetch")),
        true,
        "the fetch still runs",
      );
      const formIndex = requests.findIndex((request) => request.path === "/api/form");
      const fetchIndex = requests.findIndex((request) => request.path === "/api/model-config/fetch");
      assert.ok(formIndex >= 0, "the key save was sent");
      assert.equal(requests[formIndex].body.model_api_key, secret);
      assert.equal(formIndex < fetchIndex, true, "the key reaches the server before the fetch runs");
      assert.equal(app.screens().textContent.includes(secret), false, "the page never shows the key");
    },
    {
      fetch(record) {
        if (record.path === "/api/state") return jsonResponse(200, state);
        if (record.path === "/api/model-config/detect") {
          return jsonResponse(200, { found: true, api_base: "http://h/v1", models: ["m1"], selected: "m1", status: "ok", message: "已获取 1 个模型" });
        }
        if (record.path === "/api/model-config/fetch") {
          return jsonResponse(200, { models: ["m1"], selected: "m1", status: "ok", message: "已获取 1 个模型" });
        }
        if (record.path === "/api/form") return jsonResponse(200, { ok: true, form: {} });
        if (record.path === "/api/validate") return jsonResponse(200, { fields: [] });
        throw new Error(`unexpected request: ${record.path}`);
      },
    },
  );
});

test("changing the data directory re-detects the model config until the model fields are edited", async () => {
  const state = makeState({
    items: DETECT_ITEMS,
    screen: "params",
    defaults: DEFAULTS,
    form: { components: "main" },
    model: makeModelState({ status: "ok", models: ["m1"], selected: "m1", api_base: "http://old/v1" }),
  });
  await withApp(
    state,
    null,
    async (app, requests) => {
      assert.equal(requests.filter((request) => request.path === "/api/model-config/detect").length, 0);
      assert.equal(app.findById("in-model_api_base").value, "http://old/v1", "a refresh restores the URL from the state");
      const restoredPick = app.findById("in-model_id");
      assert.equal(restoredPick.tagName, "SELECT", "a refresh restores the fetched list");
      assert.deepEqual(restoredPick.options.map((option) => option.value), ["m1"]);
      const dataDir = app.findById("in-data_dir");
      dataDir.value = "/new/data";
      dataDir.dispatch("input");
      dataDir.dispatch("blur");
      assert.equal(
        await waitFor(() => requests.some((request) => request.path === "/api/model-config/detect" && request.body.data_dir === "/new/data")),
        true,
        "a new data directory re-detects",
      );
      assert.equal(
        await waitFor(() => app.findById("in-model_api_base").value === "http://new/v1"),
        true,
        "the detection result fills the URL",
      );
      const url = app.findById("in-model_api_base");
      url.value = "http://mine/v1";
      url.dispatch("input");
      dataDir.value = "/third/data";
      dataDir.dispatch("input");
      dataDir.dispatch("blur");
      await sleep(50);
      assert.equal(
        requests.filter((request) => request.path === "/api/model-config/detect").length,
        1,
        "an edited model URL is never overwritten by a later detection",
      );
    },
    {
      fetch(record) {
        if (record.path === "/api/state") return jsonResponse(200, state);
        if (record.path === "/api/model-config/detect") {
          return jsonResponse(200, {
            found: true,
            source: "/new/data/config.json",
            api_base: "http://new/v1",
            model: "m1",
            models: ["m1", "m2"],
            selected: "m1",
            status: "ok",
            message: "已获取 2 个模型",
          });
        }
        if (record.path === "/api/validate") return jsonResponse(200, { fields: [] });
        throw new Error(`unexpected request: ${record.path}`);
      },
    },
  );
});

test("model text from the server is rendered as text, never as markup", async () => {
  const message = '<img src=x onerror="alert(1)">';
  const source = '"><script>alert(2)</script>';
  const state = makeState({
    items: DETECT_ITEMS,
    screen: "params",
    defaults: DEFAULTS,
    form: { components: "main" },
    model: makeModelState({ status: "error", message, source }),
  });
  await withApp(
    state,
    null,
    async (app) => {
      assert.equal(app.screens().textContent.includes(message), true, "the message is shown as literal text");
      assert.equal(app.screens().textContent.includes(source), true, "the source is shown as literal text");
      assert.equal(findNode(app.screens(), (node) => node.tagName === "IMG"), null, "no markup is created");
      assert.equal(findNode(app.screens(), (node) => node.tagName === "SCRIPT"), null, "no script node is created");
    },
    {
      fetch(record) {
        if (record.path === "/api/state") return jsonResponse(200, state);
        return jsonResponse(200, { fields: [] });
      },
    },
  );
});

test("the password input reuses the text input styles without adding a design token", () => {
  const css = readFileSync(join(APP_DIR, "styles.css"), "utf8");
  const rule = css.split("}").find((block) => block.includes("input[type=text]"));
  assert.ok(rule, "the shared input rule exists");
  assert.match(rule, /input\[type=password\]/);
  assert.equal((css.match(/--[a-z-]+\s*:/g) || []).length, 15, "no new design token");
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
