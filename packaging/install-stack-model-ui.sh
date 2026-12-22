#!/bin/bash
# Sourced by install-stack.sh: interactive model-configuration screen.

ui_passwordbox() {
  local title="$1" prompt="$2" value=""
  case "$UI_MODE" in
    whiptail) whiptail --title "$title" --passwordbox "$prompt" "$(box_h)" "$(box_w)" 3>&1 1>&2 2>&3 ;;
    *)
      if ui_can_read; then
        printf '%s: ' "$prompt" >&2
        IFS= read -rs value || true
        printf '\n' >&2
      fi
      printf '%s' "$value" ;;
  esac
}

model_fetch() {
  MODELS=(); MODEL_FETCH_ERROR=""
  local out
  out="$(python3 -B "$SCRIPT_DIR/webui/model_config.py" fetch --api-base "$1" 2>/dev/null)" || true
  if [ -z "$out" ]; then MODEL_FETCH_ERROR="无法获取模型列表，请检查 URL 与网络"; return 1; fi
  eval "$(printf '%s' "$out" | python3 -c 'import json,sys,shlex
try:
    d=json.load(sys.stdin)
except Exception:
    print("MODEL_FETCH_ERROR=无法解析模型列表响应")
    raise SystemExit(0)
if not d.get("ok"):
    print("MODEL_FETCH_ERROR="+shlex.quote(str(d.get("error") or "获取模型列表失败")))
    raise SystemExit(0)
ms=[str(m) for m in d.get("models") or []]
if not ms:
    print("MODEL_FETCH_ERROR=模型服务未返回任何模型")
    raise SystemExit(0)
print("MODELS=("+" ".join(shlex.quote(m) for m in ms)+")")' 2>/dev/null)"
  [ -z "$MODEL_FETCH_ERROR" ] || return 1
  [ ${#MODELS[@]} -gt 0 ] || { MODEL_FETCH_ERROR="模型服务未返回任何模型"; return 1; }
}

model_plan_item() {
  if ! command -v python3 >/dev/null 2>&1 || [ -z "$MODEL_API_BASE" ] || [ -z "$MODEL_ID" ]; then
    printf '%s' '模型：未配置模型'
    return 0
  fi
  local prov=""
  [ -n "$MD_PROVIDER" ] && [ "$MODEL_API_BASE" = "$MD_API_BASE" ] && prov="$MD_PROVIDER / "
  printf '配置模型 → %s%s（%s）' "$prov" "$MODEL_ID" "$MODEL_API_BASE"
}

model_manual_name() {
  local name
  name="$(ui_inputbox "模型名称" "手动输入模型名（留空表示暂不配置）：" "")"
  if [ -z "$name" ]; then MODEL_API_BASE=""; MODEL_ID=""; return 0; fi
  if check_field model_id "$name"; then MODEL_ID="$name"; return 0; fi
  say "$FIELD_REASON"
  return 1
}

screen_model() {
  selected main || return 0
  noninteractive_or_no_tty && return 0
  if ! command -v python3 >/dev/null 2>&1; then
    ui_msgbox "无法配置模型" "未检测到 python3，已跳过模型配置。安装完成后可在 WebUI → 设置 → 模型 中配置。"
    return 0
  fi
  local v choice default_model args=() order=() i n keep_user=0
  case "$MODEL_SOURCE" in args|tui) keep_user=1 ;; esac
  CFG="$DATA_DIR/config.json"; WS_DIR="$DATA_DIR/workspace"
  MD_FOUND=0; MD_SOURCE=""; MD_API_BASE=""; MD_MODEL=""; MD_PROVIDER=""
  detect_model_config
  if [ "$MD_FOUND" = 1 ] && [ -n "$MD_API_BASE" ]; then
    say "检测到已有模型配置：${MD_SOURCE}"
    say "  模型服务 URL：${MD_API_BASE}"
    [ -n "$MD_MODEL" ] && say "  默认模型：${MD_MODEL}"
    if [ "$keep_user" = 0 ]; then MODEL_API_BASE="$MD_API_BASE"; MODEL_ID="$MD_MODEL"; MODEL_SOURCE="$MD_SOURCE"; fi
  else
    if [ "$keep_user" = 0 ]; then MODEL_API_BASE=""; MODEL_ID=""; fi
    say "未检测到已有模型配置，可填写模型服务 URL；示例：http://<host>:<port>/v1"
  fi
  default_model="$MODEL_ID"
  while :; do
    v="$(ui_inputbox "模型服务 URL" "请输入 OpenAI 兼容 API Base URL（留空表示暂不配置）：" "$MODEL_API_BASE")"
    v="${v:-$MODEL_API_BASE}"
    if [ -z "$v" ]; then MODEL_API_BASE=""; MODEL_ID=""; MODEL_SOURCE="tui"; return 0; fi
    if check_field model_api_base "$v"; then MODEL_API_BASE="$v"; MODEL_SOURCE="tui"; break; fi
    say "$FIELD_REASON"
  done
  v="$(ui_passwordbox "API Key（可选）" "输入模型服务 API Key；留空保留已有 key。输入不回显、不写入日志。")"
  [ -n "$v" ] && export NANOBOT_MODEL_API_KEY="$v"
  while :; do
    if model_fetch "$MODEL_API_BASE"; then
      args=(); order=(); n=0
      for i in "${!MODELS[@]}"; do
        [ "${MODELS[$i]}" = "$default_model" ] || continue
        n=$((n + 1)); args+=("m$n" "$(model_menu_label "${MODELS[$i]}")"); order+=("${MODELS[$i]}")
      done
      for i in "${!MODELS[@]}"; do
        [ "${MODELS[$i]}" = "$default_model" ] && continue
        n=$((n + 1)); args+=("m$n" "${MODELS[$i]}"); order+=("${MODELS[$i]}")
      done
      choice="$(ui_menu "选择默认模型" "请选择默认模型：" "${args[@]}" manual "手动输入模型名" skip "暂不配置")"
      case "$choice" in
        skip) MODEL_API_BASE=""; MODEL_ID=""; MODEL_SOURCE="tui"; return 0 ;;
        manual) model_manual_name && return 0 ;;
        m*) MODEL_ID="${order[${choice#m}-1]}"; return 0 ;;
      esac
    else
      ui_msgbox "获取模型列表失败" "$MODEL_FETCH_ERROR"
      choice="$(ui_menu "模型列表获取失败" "请选择下一步操作：" retry "重试" manual "手动输入模型名（非必填）" skip "暂不配置")"
      case "$choice" in
        retry) continue ;;
        manual) model_manual_name && return 0 ;;
        *) MODEL_API_BASE=""; MODEL_ID=""; MODEL_SOURCE="tui"; return 0 ;;
      esac
    fi
  done
}

model_menu_label() {
  if [ "$1" = "$MD_MODEL" ]; then printf '%s（已有默认）' "$1"; else printf '%s' "$1"; fi
}
