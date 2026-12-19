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

# ---------------------------------------------------------------- TUI overrides
# Driver mode never prints human text on stdout and never writes a log file.
say() { printf '%s\n' "$*" >&2; }
log() { :; }

# ---------------------------------------------------------------- actions
# detect: 只读检测，items + components 事件。
driver_action_detect() {
  local i c
  detect_env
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
  return 0
}

# driver_validate_field <field> <value>: one field event; returns the rule result.
driver_validate_field() {
  local field="$1" value="$2" ok=0
  if check_field "$field" "$value"; then ok=1; fi
  driver_emit_field "$field" "$ok" "$FIELD_REASON"
  [ "$ok" = 1 ]
}

# validate: 只读字段校验，字段范围与 TUI 的屏幕流程一致。
driver_action_validate() {
  local rc=0
  detect_env
  init_defaults
  SELECTED="$(printf '%s' "$COMPONENTS" | tr ',' ' ')"

  driver_validate_field prefix "$PREFIX" || rc=1
  if selected main; then
    driver_validate_field data_dir "$DATA_DIR" || rc=1
    driver_validate_field gw_port "$GW_PORT" || rc=1
    driver_validate_field ws_port "$WS_PORT" || rc=1
  fi
  if selected tts; then
    driver_validate_field tts_dir "$TTS_DIR" || rc=1
    driver_validate_field tts_port "$TTS_PORT" || rc=1
    driver_validate_field tts_host "$TTS_HOST" || rc=1
  fi
  if selected asr; then
    driver_validate_field asr_dir "$ASR_DIR" || rc=1
    driver_validate_field asr_model_dir "$ASR_MODEL_DIR" || rc=1
    driver_validate_field asr_gpu "$ASR_GPU" || rc=1
    driver_validate_field asr_port "$ASR_PORT" || rc=1
    driver_validate_field metax_image "$METAX_IMAGE" || rc=1
  fi
  driver_validate_field resident_mode "$RESIDENT_MODE" || rc=1
  driver_validate_field lan_mode "$LAN_MODE" || rc=1
  driver_validate_field components "$COMPONENTS" || rc=1
  return "$rc"
}

# ---------------------------------------------------------------- install action
# stdin commands are forwarded through a FIFO by a reader subshell; abort wakes
# a blocked `wait` with USR1, so the driver never polls a timer.

DRV_CMD_DIR=""
DRV_READER_PID=""
DRV_STEP_PID=""
DRV_ABORT=0
DRV_STEP_ABORTED=0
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
    gateway) printf '启动网关' ;;
    lan) printf '开放局域网访问' ;;
    lan_restore) printf '还原为仅本机访问' ;;
    extras) printf '安装 extras' ;;
    tts) printf '安装 TTS' ;;
    asr) printf '安装 ASR' ;;
    *) printf '%s' "$1" ;;
  esac
}

driver_step_detail() {
  case "$1" in
    main) printf '安装到 %s' "$PREFIX" ;;
    config) printf '%s' "$CFG" ;;
    gateway) printf '健康检查 http://127.0.0.1:%s/health（常驻：%s）' "$GW_PORT" "$RESIDENT_MODE" ;;
    lan) printf '开放后接口无鉴权，仅限可信内网' ;;
    lan_restore) printf '还原为仅本机访问' ;;
    extras) printf '安装到 %s' "$WS_DIR" ;;
    tts) printf '%s（端口 %s，绑定 %s）' "$TTS_DIR" "$TTS_PORT" "$TTS_HOST" ;;
    asr) printf '容器 qwen3-asr（GPU%s，端口 %s）' "$ASR_GPU" "$ASR_PORT" ;;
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

driver_kill_step() {
  local pid="$DRV_STEP_PID"
  [ -n "$pid" ] || return 0
  kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null || true
  while kill -0 "$pid" 2>/dev/null; do
    wait "$pid" 2>/dev/null || true
  done
  kill -KILL -- "-$pid" 2>/dev/null || true
  DRV_STEP_PID=""
  return 0
}

driver_run_step() {
  local rc=0
  DRV_STEP_ABORTED=0
  driver_launch_step "$1"
  if [ "$DRV_ABORT" = 1 ]; then
    driver_kill_step
    DRV_STEP_ABORTED=1
    return 130
  fi
  if wait "$DRV_STEP_PID"; then rc=0; else rc=$?; fi
  if [ "$DRV_ABORT" = 1 ]; then
    driver_kill_step
    DRV_STEP_ABORTED=1
    return 130
  fi
  DRV_STEP_PID=""
  return "$rc"
}

# STATUS keeps the report vocabulary (skipped = already ready, failed = needs
# attention); step events carry the precise protocol state.
driver_run_steps_events() {
  local i n=${#STEPS[@]} name rc start end dur cmd
  DRV_KEPT=()
  DRV_FAILED=()
  for ((i = 0; i < n; i++)); do
    STATUS[$i]="pending"
    driver_emit_step "${STEPS[$i]}" pending 0
  done
  for ((i = 0; i < n; i++)); do
    name="${STEPS[$i]}"
    if [ "$DRV_ABORT" = 1 ]; then
      STATUS[$i]="aborted"
      driver_emit_step "$name" aborted 0
      DRV_FAILED+=("$name")
      return 1
    fi
    if "detect_${name}"; then
      STATUS[$i]="already_ready"
      driver_emit_step "$name" already_ready 0
      DRV_KEPT+=("$name")
      driver_log "已就绪：${name}"
      continue
    fi
    while :; do
      driver_log "执行：${name}"
      driver_emit_step "$name" running 0
      start="$(driver_now_ms)"
      if driver_run_step "$name"; then rc=0; else rc=$?; fi
      end="$(driver_now_ms)"
      dur=$((end - start))
      if [ "$DRV_STEP_ABORTED" = 1 ]; then
        STATUS[$i]="aborted"
        driver_emit_step "$name" aborted "$dur"
        DRV_FAILED+=("$name")
        return 1
      fi
      if [ "$rc" = 0 ]; then
        STATUS[$i]="done"
        driver_emit_step "$name" done "$dur"
        driver_log "完成：${name}"
        break
      fi
      STATUS[$i]="failed"
      driver_emit_step "$name" failed "$dur"
      driver_log "失败：${name}"
      driver_read_command
      cmd="$DRV_CMD"
      case "$cmd" in
        retry) continue ;;
        skip)
          driver_emit_step "$name" skipped "$dur"
          DRV_FAILED+=("$name")
          break ;;
        abort)
          STATUS[$i]="aborted"
          driver_emit_step "$name" aborted "$dur"
          DRV_FAILED+=("$name")
          return 1 ;;
        *)
          DRV_FAILED+=("$name")
          return 1 ;;
      esac
    done
  done
  [ "${#DRV_FAILED[@]}" = 0 ]
}

driver_emit_result() {
  local rc="$1" addrs="" ext=""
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
    "\"transcript_json\":$(driver_json_str "$(stack_transcript_json)")" \
    "\"kept\":$(driver_json_array ${DRV_KEPT[@]+"${DRV_KEPT[@]}"})" \
    "\"failed\":$(driver_json_array ${DRV_FAILED[@]+"${DRV_FAILED[@]}"})"
}

# install: hello → plan → step/log → result → end；参数预检失败时只有 hello → end。
driver_action_install() {
  local rc=0
  prepare_install || return $?
  build_steps
  driver_emit_plan
  init_log
  trap 'DRV_ABORT=1' USR1
  driver_start_commands || return 1
  if driver_run_steps_events; then rc=0; else rc=$?; fi
  driver_stop_commands
  write_report || true
  driver_emit_result "$rc"
  return "$rc"
}

# driver_main: dispatch on --action; returns the action's rc and mirrors it in
# the end event. Unknown actions are a usage error with no protocol output.
driver_main() {
  case "$DRIVER_ACTION" in
    detect|validate|install)
      local action="$DRIVER_ACTION" rc=0
      driver_emit_hello "$action"
      "driver_action_${action}" || rc=$?
      driver_emit_end "$rc"
      return "$rc"
      ;;
    *)
      printf 'install-stack: --driver 需要 --action detect|validate|install（当前：%s）\n' "${DRIVER_ACTION:-<空>}" >&2
      return "$EXIT_USAGE"
      ;;
  esac
}
