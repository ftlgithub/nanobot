# install-stack-driver.sh - NDJSON driver adapter for install-stack.sh.
#
# Sourced by install-stack.sh only when --driver is given. stdout is reserved
# for the protocol (one compact JSON event per line, hello first, end last);
# human text goes to stderr. The adapter reuses the wizard's own rules
# (detect_items, check_field, component_supported) so the TUI and the WebUI
# cannot disagree.

DRIVER_PROTOCOL_VERSION=1

# ---------------------------------------------------------------- JSON encoding
# No jq and no third-party dependency: escape with bash expansion, then drop
# the remaining control bytes.
driver_json_str() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\t'/\\t}"
  s="$(printf '%s' "$s" | tr -d '\000-\037')"
  printf '"%s"' "$s"
}

driver_json_bool() { if [ "$1" = 1 ]; then printf 'true'; else printf 'false'; fi; }

# driver_emit <type> [<json key:value fragment> ...]
driver_emit() {
  local type="$1" frag="" part
  shift
  for part in "$@"; do frag+=",${part}"; done
  printf '{"v":%s,"type":%s%s}\n' "$DRIVER_PROTOCOL_VERSION" "$(driver_json_str "$type")" "$frag"
}

driver_emit_hello() { driver_emit hello "\"action\":$(driver_json_str "$1")"; }
driver_emit_end() { driver_emit end "\"rc\":$1"; }

# driver_emit_item <id> <label> <value> <state> <reason> [component]
driver_emit_item() {
  local frag
  frag="\"id\":$(driver_json_str "$1"),\"label\":$(driver_json_str "$2"),\"value\":$(driver_json_str "$3")"
  frag+=",\"state\":$(driver_json_str "$4"),\"reason\":$(driver_json_str "$5")"
  if [ -n "${6:-}" ]; then frag+=",\"component\":$(driver_json_str "$6")"; fi
  driver_emit items "$frag"
}

driver_emit_component() {
  driver_emit components "\"id\":$(driver_json_str "$1"),\"ok\":$(driver_json_bool "$2"),\"reason\":$(driver_json_str "$3")"
}

driver_emit_field() {
  driver_emit field "\"field\":$(driver_json_str "$1"),\"ok\":$(driver_json_bool "$2"),\"reason\":$(driver_json_str "$3")"
}

# Paths and ports resolved by install-stack.sh init_defaults(); the WebUI
# prefills its parameter form from this event instead of duplicating defaults.
driver_emit_defaults() {
  local frag="" k v
  for k in prefix data_dir gw_port ws_port tts_dir tts_port tts_host asr_dir asr_model_dir asr_gpu asr_port resident_mode model_api_base model_id model_source; do
    case "$k" in
      prefix) v="$PREFIX" ;;
      data_dir) v="$DATA_DIR" ;;
      gw_port) v="$GW_PORT" ;;
      ws_port) v="$WS_PORT" ;;
      tts_dir) v="$TTS_DIR" ;;
      tts_port) v="$TTS_PORT" ;;
      tts_host) v="$TTS_HOST" ;;
      asr_dir) v="$ASR_DIR" ;;
      asr_model_dir) v="$ASR_MODEL_DIR" ;;
      asr_gpu) v="$ASR_GPU" ;;
      asr_port) v="$ASR_PORT" ;;
      resident_mode) v="$RESIDENT_MODE" ;;
      model_api_base) v="$MODEL_API_BASE" ;;
      model_id) v="$MODEL_ID" ;;
      model_source) v="$MODEL_SOURCE" ;;
    esac
    frag+="${frag:+,}$(driver_json_str "$k"):$(driver_json_str "$v")"
  done
  driver_emit defaults "\"defaults\":{${frag}}"
}

# ---------------------------------------------------------------- TUI overrides
# Driver mode never prints human text on stdout and never writes a log file.
say() { printf '%s\n' "$*" >&2; }
log() { :; }

# ---------------------------------------------------------------- actions
# detect: 只读检测，items + components 事件。
driver_action_detect() {
  local i c
  detect_env
  init_defaults
  detect_items
  for i in "${!ITEM_ID[@]}"; do
    driver_emit_item "${ITEM_ID[$i]}" "${ITEM_LABEL[$i]}" "${ITEM_VALUE[$i]}" \
      "${ITEM_STATE[$i]}" "${ITEM_REASON[$i]}" ""
  done
  for c in main extras tts asr; do
    if component_supported "$c"; then
      driver_emit_component "$c" 1 ""
    else
      driver_emit_component "$c" 0 "$UNSUPPORTED_REASON"
    fi
  done
  driver_emit_defaults
  return 0
}

# driver_check_field <emit> <field> <value>: apply one shared field rule.
# emit=1 prints a field event (validate); emit=0 stays silent and reports the
# reason on stderr (install preflight).
driver_check_field() {
  local emit="$1" field="$2" value="$3" ok=0
  if check_field "$field" "$value"; then ok=1; fi
  if [ "$emit" = 1 ]; then
    driver_emit_field "$field" "$ok" "$FIELD_REASON"
  elif [ "$ok" = 0 ]; then
    printf 'install-stack: %s：%s\n' "$field" "$FIELD_REASON" >&2
  fi
  [ "$ok" = 1 ]
}

# The field set shared by the validate action and the install preflight.
driver_check_fields() { # <emit>
  local emit="$1" rc=0
  driver_check_field "$emit" prefix "$PREFIX" || rc=1
  if selected main; then
    driver_check_field "$emit" data_dir "$DATA_DIR" || rc=1
    driver_check_field "$emit" gw_port "$GW_PORT" || rc=1
    driver_check_field "$emit" ws_port "$WS_PORT" || rc=1
    driver_check_field "$emit" model_api_base "$MODEL_API_BASE" || rc=1
    driver_check_field "$emit" model_id "$MODEL_ID" || rc=1
  fi
  if selected tts; then
    driver_check_field "$emit" tts_dir "$TTS_DIR" || rc=1
    driver_check_field "$emit" tts_port "$TTS_PORT" || rc=1
    driver_check_field "$emit" tts_host "$TTS_HOST" || rc=1
  fi
  if selected asr; then
    driver_check_field "$emit" asr_dir "$ASR_DIR" || rc=1
    driver_check_field "$emit" asr_model_dir "$ASR_MODEL_DIR" || rc=1
    driver_check_field "$emit" asr_gpu "$ASR_GPU" || rc=1
    driver_check_field "$emit" asr_port "$ASR_PORT" || rc=1
    driver_check_field "$emit" metax_image "$METAX_IMAGE" || rc=1
  fi
  driver_check_field "$emit" resident_mode "$RESIDENT_MODE" || rc=1
  driver_check_field "$emit" lan_mode "$LAN_MODE" || rc=1
  driver_check_field "$emit" components "$COMPONENTS" || rc=1
  return "$rc"
}

# validate: 只读字段校验，字段范围与 TUI 的屏幕流程一致。
driver_action_validate() {
  detect_env
  init_defaults
  SELECTED="$(printf '%s' "$COMPONENTS" | tr ',' ' ')"
  driver_check_fields 1
}

# ---------------------------------------------------------------- install action
# stdin commands are forwarded through a FIFO by a reader subshell; abort wakes
# a blocked `wait` with USR1, so the driver never polls a timer.

DRV_CMD_DIR=""
DRV_READER_PID=""
DRV_STEP_PID=""
DRV_ABORT=0
DRV_CMD=""
DRV_KEPT=()
DRV_FAILED=()

driver_json_array() {
  local out="" x
  for x in "$@"; do out+="${out:+,}$(driver_json_str "$x")"; done
  printf '[%s]' "$out"
}

driver_emit_log() { driver_emit log "\"line\":$(driver_json_str "$1")"; }

driver_log() {
  driver_emit_log "$*"
  if [ -n "$LOG_FILE" ]; then printf '%s %s\n' "$(date +%H:%M:%S)" "$*" >> "$LOG_FILE"; fi
  return 0
}

driver_log_sink() {
  local line
  while IFS= read -r line; do
    driver_emit_log "$line"
    if [ -n "$LOG_FILE" ]; then printf '%s\n' "$line" >> "$LOG_FILE"; fi
  done
  return 0
}

driver_emit_step() {
  local id="$1" state="$2" dur="${3:-0}"
  driver_emit step "\"id\":$(driver_json_str "$id"),\"state\":$(driver_json_str "$state"),\"duration_ms\":${dur:-0}"
}

driver_step_title() {
  case "$1" in
    main) printf '安装主程序' ;;
    config) printf '初始化配置' ;;
    auth_default) printf '配置默认值' ;;
    model) printf '配置模型' ;;
    gateway) printf '启动网关' ;;
    lan) printf '开放局域网访问' ;;
    lan_restore) printf '还原为仅本机访问' ;;
    extras) printf '安装 extras' ;;
    tts) printf '安装 TTS' ;;
    asr) printf '安装 ASR' ;;
    uninstall_gateway) printf '卸载网关' ;;
    uninstall_tts) printf '卸载 TTS' ;;
    uninstall_stt) printf '卸载 STT' ;;
    uninstall_asr) printf '卸载 ASR' ;;
    purge) printf '清理程序文件' ;;
    *) printf '%s' "$1" ;;
  esac
}

# purge 步骤详情按 UNINSTALL_PURGE（所选且已安装）列目录，条件与 purge_files()
# 一致：安装目录内有数据目录且未选择删除数据时保留安装目录；数据目录只在
# 确实会被删除时给出路径；TTS/STT 只在本实例 prefix 之下时才列出。组件顺序
# 固定为 gateway、tts、stt、asr。
driver_purge_detail() {
  local dirs="" gateway=0 nested=0 data_deleted=0
  case " $UNINSTALL_PURGE " in *" gateway "*) gateway=1 ;; esac
  case "$DATA_DIR/" in "$PREFIX"/*) nested=1 ;; esac
  if [ "$gateway" = 1 ] && { [ "$nested" = 0 ] || [ "$PURGE_DATA" = 1 ]; }; then
    dirs="$PREFIX"
  fi
  case " $UNINSTALL_PURGE " in *" tts "*) if instance_owns_path "$TTS_DIR"; then dirs+="${dirs:+、}$TTS_DIR"; fi ;; esac
  case " $UNINSTALL_PURGE " in *" stt "*) if instance_owns_path "$STT_DIR"; then dirs+="${dirs:+、}$STT_DIR"; fi ;; esac
  case " $UNINSTALL_PURGE " in *" asr "*) dirs+="${dirs:+、}$ASR_DIR" ;; esac
  if [ "$PURGE_DATA" = 1 ]; then
    if [ "$nested" = 1 ]; then
      if [ "$gateway" = 1 ]; then data_deleted=1; fi
    fi
    case "$DATA_DIR" in "$PREFIX"/*) ;; *) data_deleted=1 ;; esac
  fi
  printf '程序目录：%s；数据目录：%s' "${dirs:-保留}" \
    "$([ "$data_deleted" = 1 ] && printf '删除（%s）' "$DATA_DIR" || printf '保留')"
}

driver_step_detail() {
  case "$1" in
    main) printf '安装到 %s' "$PREFIX" ;;
    config) printf '%s' "$CFG" ;;
    auth_default) printf 'channels.websocket.websocketRequiresToken（缺失才写，改前备份）' ;;
    model) printf '%s → %s（模型：%s）' "${MODEL_API_BASE:-未指定 URL}" "$CFG" "${MODEL_ID:-未指定}" ;;
    gateway) printf '健康检查 http://127.0.0.1:%s/health（常驻：%s）' "$GW_PORT" "$RESIDENT_MODE" ;;
    lan) printf '开放后接口无鉴权，仅限可信内网；网关重启后生效' ;;
    lan_restore) printf '移除放行补丁并把 websocketRequiresToken 改回 true；网关重启后生效' ;;
    extras) printf '安装到 %s' "$WS_DIR" ;;
    tts) printf '%s（端口 %s，绑定 %s）' "$TTS_DIR" "$TTS_PORT" "$TTS_HOST" ;;
    asr) printf '容器 qwen3-asr（GPU%s，端口 %s）' "$ASR_GPU" "$ASR_PORT" ;;
    uninstall_gateway) printf '停止守护进程，移除 PM2 应用 %s 与 systemd 单元' "${PM2_NS:-nanobot}-gateway" ;;
    uninstall_tts) printf '%s（%s）' "$TTS_NAME" "$TTS_DIR" ;;
    uninstall_stt) printf '%s（%s）' "$STT_NAME" "$STT_DIR" ;;
    uninstall_asr) printf '容器 qwen3-asr（保留镜像）' ;;
    purge) driver_purge_detail ;;
    *) printf '' ;;
  esac
}

driver_emit_plan() {
  local steps="" id
  for id in ${STEPS[@]+"${STEPS[@]}"}; do
    steps+="${steps:+,}{\"id\":$(driver_json_str "$id"),\"title\":$(driver_json_str "$(driver_step_title "$id")"),\"detail\":$(driver_json_str "$(driver_step_detail "$id")")}"
  done
  driver_emit plan "\"steps\":[${steps}]" "\"impact\":$(driver_json_str "$(impact_note)")"
}

# No GNU date on macOS: fall back to whole seconds when %3N is not expanded.
driver_now_ms() {
  local t
  t="$(date +%s%3N 2>/dev/null || true)"
  case "$t" in ''|*[!0-9]*) t="$(date +%s)000" ;; esac
  printf '%s' "$t"
}

# Accepts {"cmd":"..."} and, for hand-driven runs, the bare word.
driver_cmd_of() {
  local line="$1" rest
  case "$line" in
    retry|skip|abort) printf '%s' "$line"; return 0 ;;
  esac
  case "$line" in
    *'"cmd"'*)
      rest="${line#*\"cmd\"}"
      rest="${rest#*:}"
      rest="${rest#*\"}"
      rest="${rest%%\"*}"
      case "$rest" in retry|skip|abort) printf '%s' "$rest"; return 0 ;; esac
      ;;
  esac
  printf ''
}

driver_stdin_reader() {
  local line cmd
  while IFS= read -r line <&4 || [ -n "$line" ]; do
    cmd="$(driver_cmd_of "$line")"
    [ -n "$cmd" ] || continue
    printf '%s\n' "$cmd" >&3 2>/dev/null || return 0
    if [ "$cmd" = abort ]; then kill -USR1 "$$" 2>/dev/null || true; fi
  done
  printf '%s\n' __eof >&3 2>/dev/null
  return 0
}

driver_start_commands() {
  DRV_CMD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/install-stack-driver.XXXXXX")" || return 1
  mkfifo "$DRV_CMD_DIR/commands" || return 1
  exec 3<>"$DRV_CMD_DIR/commands" || return 1
  exec 4<&0
  ( driver_stdin_reader ) &
  DRV_READER_PID=$!
  return 0
}

driver_stop_commands() {
  if [ -n "$DRV_READER_PID" ]; then
    kill "$DRV_READER_PID" 2>/dev/null || true
    wait "$DRV_READER_PID" 2>/dev/null || true
    DRV_READER_PID=""
  fi
  if [ -n "$DRV_CMD_DIR" ]; then
    exec 3>&-
    exec 4<&-
    rm -rf "$DRV_CMD_DIR"
    DRV_CMD_DIR=""
  fi
  return 0
}

# DRV_CMD is the command word, or __eof when stdin closed.
driver_read_command() {
  local line=""
  DRV_CMD=""
  if IFS= read -r line <&3; then DRV_CMD="$line"; else DRV_CMD="__eof"; fi
  return 0
}

# Run one step in its own process group (job control) so abort can TERM the
# whole pipeline, then KILL whatever survives.
driver_launch_step() {
  local name="$1"
  set -m
  (
    set +e
    "run_${name}" </dev/null 2>&1 | driver_log_sink
    exit "${PIPESTATUS[0]}"
  ) &
  DRV_STEP_PID=$!
  set +m
}

# A group that ignores TERM must not block abort: poll it for a bounded grace,
# then KILL unconditionally instead of letting KILL depend on wait returning.
# bash 3.2 cannot bound wait directly, so the grace is a SECONDS deadline.
DRIVER_KILL_GRACE_SECS=2

driver_kill_step() {
  local pid="$DRV_STEP_PID" deadline
  [ -n "$pid" ] || return 0
  kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null || true
  deadline=$((SECONDS + DRIVER_KILL_GRACE_SECS))
  while kill -0 -- "-$pid" 2>/dev/null && [ "$SECONDS" -lt "$deadline" ]; do :; done
  kill -KILL -- "-$pid" 2>/dev/null || kill -KILL "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  DRV_STEP_PID=""
  return 0
}

# ui_run_step <id>: run one step, recording its duration (UI_STEP_MS) and
# whether abort stopped it (UI_STEP_ABORTED).
ui_run_step() {
  local rc=0 start end
  start="$(driver_now_ms)"
  driver_launch_step "$1"
  if [ "$DRV_ABORT" = 1 ]; then
    driver_kill_step
    UI_STEP_ABORTED=1
  elif wait "$DRV_STEP_PID"; then
    rc=0
  else
    rc=$?
  fi
  if [ "$UI_STEP_ABORTED" != 1 ] && [ "$DRV_ABORT" = 1 ]; then
    driver_kill_step
    UI_STEP_ABORTED=1
  fi
  end="$(driver_now_ms)"
  UI_STEP_MS=$((end - start))
  if [ "$UI_STEP_ABORTED" = 1 ]; then rc=130; fi
  DRV_STEP_PID=""
  return "$rc"
}

# The driver half of run_steps (install-stack.sh owns the loop).

ui_step() {
  local id="$1" state="$2" dur="${3:-0}"
  if [ "$state" = running ]; then driver_log "执行：$id"; fi
  driver_emit_step "$id" "$state" "$dur"
  case "$state" in
    already_ready) driver_log "已就绪：$id"; DRV_KEPT+=("$id") ;;
    done) driver_log "完成：$id" ;;
    failed) driver_log "失败：$id" ;;
    aborted) DRV_FAILED+=("$id") ;;
  esac
}

ui_progress() { :; }

ui_stop_requested() { [ "$DRV_ABORT" = 1 ]; }

# handle_step_failure <id>: stdin decides. 0 retry, 1 skip, 2 abort, 3 stop.
handle_step_failure() {
  driver_read_command
  case "$DRV_CMD" in
    retry) return 0 ;;
    skip) DRV_FAILED+=("$1"); return 1 ;;
    abort) return 2 ;;
    *) DRV_FAILED+=("$1"); return 3 ;;
  esac
}

driver_emit_result() {
  local rc="$1" addrs="" ext="" model=""
  model="\"configured\":$(driver_json_bool "$MODEL_CONFIGURED")"
  model+=",\"provider\":$(driver_json_str "$MODEL_PROVIDER")"
  model+=",\"preset\":$(driver_json_str "$MODEL_PRESET")"
  model+=",\"model\":$(driver_json_str "$MODEL_MODEL")"
  model+=",\"api_base\":$(driver_json_str "$MODEL_RESOLVED_BASE")"
  model+=",\"config_path\":$(driver_json_str "$MODEL_CONFIG_PATH")"
  if selected main; then
    addrs+="\"gateway\":$(driver_json_str "http://$(host_ip):${WS_PORT}")"
    addrs+=",\"health\":$(driver_json_str "http://127.0.0.1:${GW_PORT}/health")"
  fi
  if selected tts; then
    addrs+="${addrs:+,}\"tts\":$(driver_json_str "http://$(host_ip):${TTS_PORT}")"
  fi
  if selected asr; then
    addrs+="${addrs:+,}\"asr\":$(driver_json_str "http://127.0.0.1:${ASR_PORT}/v1/audio/transcriptions")"
  fi
  ext="\"gateway\":$(driver_json_str "$(stack_gateway_address)")"
  ext+=",\"tts\":$(driver_json_str "$(stack_tts_address)")"
  ext+=",\"client_id\":$(driver_json_str "$(stack_client_id)")"
  driver_emit result \
    "\"exit_code\":$rc" \
    "\"report_path\":$(driver_json_str "$REPORT_FILE")" \
    "\"log_path\":$(driver_json_str "$(log_file_path)")" \
    "\"addresses\":{${addrs}}" \
    "\"extension_values\":{${ext}}" \
    "\"model\":{${model}}" \
    "\"transcript_json\":$(driver_json_str "$(stack_transcript_json)")" \
    "\"kept\":$(driver_json_array ${DRV_KEPT[@]+"${DRV_KEPT[@]}"})" \
    "\"failed\":$(driver_json_array ${DRV_FAILED[@]+"${DRV_FAILED[@]}"})"
}

# install: hello → plan → step/log → result → end；参数预检失败时只有 hello → end。
driver_action_install() {
  local rc=0
  MODE="install"
  # Same field rules as --action validate, before screen_voice can coerce or
  # drop invalid values (resident_mode, lan_mode, tts_host).
  detect_env
  init_defaults
  SELECTED="$(printf '%s' "$COMPONENTS" | tr ',' ' ')"
  driver_check_fields 0 || return 1
  prepare_install || return $?
  build_steps
  driver_emit_plan
  init_log
  trap 'DRV_ABORT=1' USR1
  driver_start_commands || return 1
  if run_steps; then rc=0; else rc=$?; fi
  driver_stop_commands
  write_report || true
  driver_emit_result "$rc"
  return "$rc"
}

# ---------------------------------------------------------------- uninstall action
driver_uninstall_validate() {
  local k c
  for k in $KEEP_LIST; do
    case "$k" in
      gateway|tts|stt|asr) ;;
      *) printf 'install-stack: 无效的保留组件：%s\n' "$k" >&2; return 1 ;;
    esac
  done
  if [ "$COMPONENTS_GIVEN" = 1 ]; then
    case "$COMPONENTS" in
      ''|*[!a-z,]*|,*|*,|*,,*)
        printf 'install-stack: 无效的组件列表：%s\n' "$COMPONENTS" >&2; return 1 ;;
    esac
    for c in $(printf '%s' "$COMPONENTS" | tr ',' ' '); do
      case "$c" in
        gateway|tts|stt|asr) ;;
        *) printf 'install-stack: 无效的卸载组件：%s\n' "$c" >&2; return 1 ;;
      esac
    done
  fi
  return 0
}

# uninstall: hello → components（检测到的本栈组件）→ plan → step/log → result → end。
# 删除目标只来自检测/默认值，客户端传入的路径等参数在 parse_args 已忽略。
driver_action_uninstall() {
  local rc=0 c requested=""
  MODE="uninstall"
  detect_env
  init_defaults
  driver_uninstall_validate || return 1
  for c in gateway tts stt asr; do
    if "${c}_installed"; then
      driver_emit_component "$c" 1 ""
    else
      driver_emit_component "$c" 0 "already_ready"
    fi
  done
  if [ "$COMPONENTS_GIVEN" = 1 ]; then
    requested="$(printf '%s' "$COMPONENTS" | tr ',' ' ')"
  else
    requested="gateway tts stt asr"
  fi
  UNINSTALL_SELECTED=""
  UNINSTALL_PURGE=""
  DRV_KEPT=()
  for c in $requested; do
    case " $KEEP_LIST " in
      *" $c "*) DRV_KEPT+=("uninstall_$c") ;;
      *) UNINSTALL_SELECTED+="$c " ;;
    esac
  done
  for c in $UNINSTALL_SELECTED; do
    if "${c}_installed"; then UNINSTALL_PURGE+="$c "; fi
  done
  build_uninstall_steps
  driver_emit_plan
  init_log
  trap 'DRV_ABORT=1' USR1
  driver_start_commands || return 1
  if run_steps; then rc=0; else rc=$?; fi
  driver_stop_commands
  write_report || true
  driver_emit_result "$rc"
  return "$rc"
}

# driver_main: dispatch on --action; returns the action's rc and mirrors it in
# the end event. Unknown actions are a usage error with no protocol output.
driver_main() {
  case "$DRIVER_ACTION" in
    detect|validate|install|uninstall)
      local action="$DRIVER_ACTION" rc=0
      driver_emit_hello "$action"
      "driver_action_${action}" || rc=$?
      driver_emit_end "$rc"
      return "$rc"
      ;;
    *)
      printf 'install-stack: --driver 需要 --action detect|validate|install|uninstall（当前：%s）\n' "${DRIVER_ACTION:-<空>}" >&2
      return "$EXIT_USAGE"
      ;;
  esac
}
