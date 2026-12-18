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

# driver_main: dispatch on --action; returns the action's rc and mirrors it in
# the end event. Unknown actions are a usage error with no protocol output.
driver_main() {
  case "$DRIVER_ACTION" in
    detect|validate)
      local action="$DRIVER_ACTION" rc=0
      driver_emit_hello "$action"
      "driver_action_${action}" || rc=$?
      driver_emit_end "$rc"
      return "$rc"
      ;;
    *)
      printf 'install-stack: --driver 需要 --action detect|validate（当前：%s）\n' "${DRIVER_ACTION:-<空>}" >&2
      return "$EXIT_USAGE"
      ;;
  esac
}
