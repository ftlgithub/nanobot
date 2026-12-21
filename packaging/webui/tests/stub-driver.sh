#!/bin/bash
# Stub driver for packaging/webui/tests/test_http.py.
#
# Stands in for install-stack.sh --driver: records argv and the environment it
# received, emits v1 NDJSON for detect/validate/install, and switches behavior
# through $STUB_DIR/mode (detect/validate: normal, sleep, garbage) and
# $STUB_DIR/install_mode (install: success, slow, fail, hang, garbage).
set -u

dir="${STUB_DIR:?STUB_DIR not set}"
printf '%s\n' "$@" > "$dir/argv.last"
env > "$dir/env.last"

mode="$(cat "$dir/mode" 2>/dev/null || echo normal)"
action=""
previous=""
for arg in "$@"; do
  if [ "$previous" = "--action" ]; then
    action="$arg"
  fi
  previous="$arg"
done

case "$mode" in
  sleep) sleep 2 ;;
  garbage)
    printf 'not json\n'
    exit 0
    ;;
esac

emit() { printf '%s\n' "$1"; }

if [ "$action" = install ]; then
  install_mode="$(cat "$dir/install_mode" 2>/dev/null || echo success)"
  printf 'install\n' >> "$dir/invocations.log"
  printf '%s\n' "$$" > "$dir/install.pid"
  case "$install_mode" in
    garbage)
      emit '{"v":1,"type":"hello","action":"install"}'
      printf 'not json\n'
      exit 0
      ;;
    hang)
      emit '{"v":1,"type":"hello","action":"install"}'
      emit '{"v":1,"type":"plan","steps":[{"id":"main","title":"安装主程序","detail":"慢步骤"}]}'
      emit '{"v":1,"type":"step","id":"main","state":"running","duration_ms":0}'
      emit '{"v":1,"type":"log","line":"正在执行一个不会结束的步骤"}'
      sleep 120 &
      child=$!
      printf '%s\n' "$child" > "$dir/child.pid"
      wait "$child"
      exit 0
      ;;
    fail)
      emit '{"v":1,"type":"hello","action":"install"}'
      emit '{"v":1,"type":"plan","steps":[{"id":"main","title":"安装主程序","detail":"安装到 /stub/prefix"},{"id":"config","title":"初始化配置","detail":"生成 config.json"},{"id":"gateway","title":"启动网关","detail":"健康检查"}]}'
      emit '{"v":1,"type":"log","line":"==> step main start"}'
      emit '{"v":1,"type":"step","id":"main","state":"running","duration_ms":0}'
      sleep 0.05
      emit '{"v":1,"type":"log","line":"main installed"}'
      emit '{"v":1,"type":"step","id":"main","state":"done","duration_ms":50}'
      emit '{"v":1,"type":"step","id":"config","state":"running","duration_ms":0}'
      emit '{"v":1,"type":"log","line":"config failing"}'
      emit '{"v":1,"type":"step","id":"config","state":"failed","duration_ms":70}'
      emit '{"v":1,"type":"log","line":"等待失败处理命令"}'
      IFS= read -r cmdline || cmdline=""
      printf '%s\n' "$cmdline" > "$dir/commands.log.tmp"
      mv "$dir/commands.log.tmp" "$dir/commands.log"
      case "$cmdline" in
        *retry*)
          emit '{"v":1,"type":"log","line":"==> retry config"}'
          emit '{"v":1,"type":"step","id":"config","state":"running","duration_ms":0}'
          sleep 0.05
          emit '{"v":1,"type":"log","line":"config fixed"}'
          emit '{"v":1,"type":"step","id":"config","state":"done","duration_ms":60}'
          emit '{"v":1,"type":"step","id":"gateway","state":"running","duration_ms":0}'
          sleep 0.05
          emit '{"v":1,"type":"step","id":"gateway","state":"done","duration_ms":30}'
          printf '%s\n' '# 安装报告' '- marker: STUB-REPORT-MARKER' > "$dir/report.md"
          printf '{"v":1,"type":"result","exit_code":0,"report_path":"%s","log_path":"%s","addresses":{"gateway":"http://192.168.12.26:8765","health":"http://127.0.0.1:18790/health","tts":"http://192.168.12.26:8081"},"extension_values":{"gateway":"192.168.12.26:8765","tts":"http://192.168.12.26:8081","client_id":"dct-extension","platform":"http://platform.invalid:9000"},"transcript_json":"\\"transcription\\": {\\"enabled\\": true}","kept":[],"failed":[]}\n' "$dir/report.md" "$dir/stub.log"
          emit '{"v":1,"type":"end","rc":0}'
          exit 0
          ;;
        *skip*)
          emit '{"v":1,"type":"log","line":"==> skip config"}'
          emit '{"v":1,"type":"step","id":"config","state":"skipped","duration_ms":70}'
          emit '{"v":1,"type":"step","id":"gateway","state":"running","duration_ms":0}'
          sleep 0.05
          emit '{"v":1,"type":"step","id":"gateway","state":"done","duration_ms":30}'
          printf '%s\n' '# 安装报告' '- marker: STUB-REPORT-MARKER' > "$dir/report.md"
          printf '{"v":1,"type":"result","exit_code":1,"report_path":"%s","log_path":"%s","addresses":{},"extension_values":{"gateway":"","tts":"","client_id":"dct-extension"},"transcript_json":"","kept":[],"failed":["config"]}\n' "$dir/report.md" "$dir/stub.log"
          emit '{"v":1,"type":"end","rc":1}'
          exit 1
          ;;
        *)
          emit '{"v":1,"type":"log","line":"==> abort config"}'
          emit '{"v":1,"type":"step","id":"config","state":"aborted","duration_ms":70}'
          printf '%s\n' '# 安装报告' '- marker: STUB-REPORT-MARKER' > "$dir/report.md"
          printf '{"v":1,"type":"result","exit_code":1,"report_path":"%s","log_path":"%s","addresses":{},"extension_values":{"gateway":"","tts":"","client_id":"dct-extension"},"transcript_json":"","kept":[],"failed":["config"]}\n' "$dir/report.md" "$dir/stub.log"
          emit '{"v":1,"type":"end","rc":1}'
          exit 1
          ;;
      esac
      ;;
    slow)
      emit '{"v":1,"type":"hello","action":"install"}'
      emit '{"v":1,"type":"plan","steps":[{"id":"main","title":"安装主程序","detail":"安装到 /stub/prefix"},{"id":"config","title":"初始化配置","detail":"生成 config.json"},{"id":"gateway","title":"启动网关","detail":"健康检查"},{"id":"tts","title":"安装 TTS","detail":"安装语音服务"}]}'
      emit '{"v":1,"type":"step","id":"main","state":"running","duration_ms":0}'
      emit '{"v":1,"type":"log","line":"line-1 main start"}'
      sleep 0.35
      emit '{"v":1,"type":"log","line":"line-2 main progress"}'
      emit '{"v":1,"type":"step","id":"main","state":"done","duration_ms":350}'
      emit '{"v":1,"type":"step","id":"config","state":"running","duration_ms":0}'
      emit '{"v":1,"type":"log","line":"line-3 config start"}'
      sleep 0.35
      emit '{"v":1,"type":"step","id":"config","state":"done","duration_ms":350}'
      emit '{"v":1,"type":"step","id":"gateway","state":"running","duration_ms":0}'
      emit '{"v":1,"type":"log","line":"line-4 gateway start"}'
      sleep 0.35
      emit '{"v":1,"type":"step","id":"gateway","state":"done","duration_ms":350}'
      emit '{"v":1,"type":"step","id":"tts","state":"running","duration_ms":0}'
      emit '{"v":1,"type":"log","line":"line-5 tts start"}'
      sleep 0.35
      emit '{"v":1,"type":"log","line":"line-6 tts done"}'
      emit '{"v":1,"type":"step","id":"tts","state":"done","duration_ms":350}'
      printf '%s\n' '# 安装报告' '- marker: STUB-REPORT-MARKER' > "$dir/report.md"
      printf '{"v":1,"type":"result","exit_code":0,"report_path":"%s","log_path":"%s","addresses":{"gateway":"http://192.168.12.26:8765","health":"http://127.0.0.1:18790/health","tts":"http://192.168.12.26:8081"},"extension_values":{"gateway":"192.168.12.26:8765","tts":"http://192.168.12.26:8081","client_id":"dct-extension","platform":"http://platform.invalid:9000"},"transcript_json":"\\"transcription\\": {\\"enabled\\": true}","kept":[],"failed":[]}\n' "$dir/report.md" "$dir/stub.log"
      emit '{"v":1,"type":"end","rc":0}'
      exit 0
      ;;
    *)
      emit '{"v":1,"type":"hello","action":"install"}'
      emit '{"v":1,"type":"plan","steps":[{"id":"main","title":"安装主程序","detail":"安装到 /stub/prefix"},{"id":"config","title":"初始化配置","detail":"生成 config.json"},{"id":"gateway","title":"启动网关","detail":"健康检查"}]}'
      emit '{"v":1,"type":"step","id":"main","state":"running","duration_ms":0}'
      emit '{"v":1,"type":"log","line":"==> step main start"}'
      sleep 0.05
      emit '{"v":1,"type":"log","line":"main installed"}'
      emit '{"v":1,"type":"step","id":"main","state":"done","duration_ms":120}'
      emit '{"v":1,"type":"step","id":"config","state":"already_ready","duration_ms":0}'
      emit '{"v":1,"type":"log","line":"已就绪：config"}'
      emit '{"v":1,"type":"step","id":"gateway","state":"running","duration_ms":0}'
      sleep 0.05
      emit '{"v":1,"type":"log","line":"gateway started"}'
      emit '{"v":1,"type":"step","id":"gateway","state":"done","duration_ms":80}'
      printf '%s\n' '# 安装报告' '- marker: STUB-REPORT-MARKER' > "$dir/report.md"
      printf '{"v":1,"type":"result","exit_code":0,"report_path":"%s","log_path":"%s","addresses":{"gateway":"http://192.168.12.26:8765","health":"http://127.0.0.1:18790/health","tts":"http://192.168.12.26:8081"},"extension_values":{"gateway":"192.168.12.26:8765","tts":"http://192.168.12.26:8081","client_id":"dct-extension","platform":"http://platform.invalid:9000"},"transcript_json":"\\"transcription\\": {\\"enabled\\": true}","kept":["config"],"failed":[]}\n' "$dir/report.md" "$dir/stub.log"
      emit '{"v":1,"type":"end","rc":0}'
      exit 0
      ;;
  esac
fi

if [ "$action" = uninstall ]; then
  uninstall_mode="$(cat "$dir/uninstall_mode" 2>/dev/null || echo normal)"
  installed="$(cat "$dir/installed" 2>/dev/null || echo gateway,tts,asr)"
  keep=""
  purge=0
  purge_data=0
  previous=""
  for arg in "$@"; do
    case "$previous" in
      --keep) keep="$arg" ;;
    esac
    case "$arg" in
      --purge) purge=1 ;;
      --purge-data) purge_data=1 ;;
    esac
    previous="$arg"
  done
  has_item() { case ",$1," in *",$2,"*) return 0 ;; esac; return 1; }
  printf 'uninstall\n' >> "$dir/invocations.log"
  emit '{"v":1,"type":"hello","action":"uninstall"}'
  for c in gateway tts stt asr; do
    if has_item "$installed" "$c"; then
      emit "{\"v\":1,\"type\":\"components\",\"id\":\"$c\",\"ok\":true,\"reason\":\"\"}"
    else
      emit "{\"v\":1,\"type\":\"components\",\"id\":\"$c\",\"ok\":false,\"reason\":\"already_ready\"}"
    fi
  done
  # Detection probe: everything kept and no purge means there is no step to run.
  if [ "$keep" = "gateway,tts,stt,asr" ] && [ "$purge" = 0 ]; then
    emit '{"v":1,"type":"plan","steps":[]}'
    emit '{"v":1,"type":"result","exit_code":0,"report_path":"","log_path":"","addresses":{},"extension_values":{},"transcript_json":"","kept":["uninstall_gateway","uninstall_tts","uninstall_stt","uninstall_asr"],"failed":[]}'
    emit '{"v":1,"type":"end","rc":0}'
    exit 0
  fi
  steps=""
  for c in gateway tts stt asr; do
    if ! has_item "$keep" "$c"; then
      steps+="${steps:+,}{\"id\":\"uninstall_$c\",\"title\":\"卸载 $c\",\"detail\":\"stub uninstall $c\"}"
    fi
  done
  [ "$purge" = 1 ] && steps+="${steps:+,}{\"id\":\"purge\",\"title\":\"清理程序文件\",\"detail\":\"stub purge\"}"
  emit "{\"v\":1,\"type\":\"plan\",\"steps\":[$steps]}"
  failed=0
  failed_json=""
  for c in gateway tts stt asr; do
    if has_item "$keep" "$c"; then continue; fi
    if ! has_item "$installed" "$c"; then
      emit "{\"v\":1,\"type\":\"step\",\"id\":\"uninstall_$c\",\"state\":\"already_ready\",\"duration_ms\":0}"
      continue
    fi
    emit "{\"v\":1,\"type\":\"step\",\"id\":\"uninstall_$c\",\"state\":\"running\",\"duration_ms\":0}"
    if [ "$uninstall_mode" = foreign ] && [ "$c" = gateway ]; then
      emit '{"v":1,"type":"log","line":"PM2 应用 nanobot-gateway 不属于本栈（/srv/other），保留"}'
      emit "{\"v\":1,\"type\":\"step\",\"id\":\"uninstall_$c\",\"state\":\"failed\",\"duration_ms\":10}"
      IFS= read -r cmdline || cmdline=""
      printf '%s\n' "$cmdline" > "$dir/commands.log.tmp"
      mv "$dir/commands.log.tmp" "$dir/commands.log"
      case "$cmdline" in
        *skip*)
          emit "{\"v\":1,\"type\":\"step\",\"id\":\"uninstall_$c\",\"state\":\"skipped\",\"duration_ms\":10}"
          failed=1
          failed_json="\"uninstall_$c\""
          continue
          ;;
        *)
          emit "{\"v\":1,\"type\":\"step\",\"id\":\"uninstall_$c\",\"state\":\"aborted\",\"duration_ms\":10}"
          printf '%s\n' '# 卸载报告' '- marker: STUB-REPORT-MARKER' > "$dir/report.md"
          emit "{\"v\":1,\"type\":\"result\",\"exit_code\":1,\"report_path\":\"$dir/report.md\",\"log_path\":\"$dir/stub.log\",\"addresses\":{},\"extension_values\":{\"gateway\":\"\",\"tts\":\"\",\"client_id\":\"dct-extension\"},\"transcript_json\":\"\",\"kept\":[],\"failed\":[\"uninstall_$c\"]}"
          emit '{"v":1,"type":"end","rc":1}'
          exit 1
          ;;
      esac
    fi
    emit "{\"v\":1,\"type\":\"log\",\"line\":\"已删除 $c\"}"
    emit "{\"v\":1,\"type\":\"step\",\"id\":\"uninstall_$c\",\"state\":\"done\",\"duration_ms\":10}"
  done
  if [ "$purge" = 1 ]; then
    emit '{"v":1,"type":"step","id":"purge","state":"running","duration_ms":0}'
    if [ "$purge_data" = 1 ]; then emit '{"v":1,"type":"log","line":"已删除数据目录"}'; fi
    emit '{"v":1,"type":"log","line":"已删除程序文件"}'
    emit '{"v":1,"type":"step","id":"purge","state":"done","duration_ms":10}'
  fi
  kept_json=""
  for c in gateway tts stt asr; do
    if has_item "$keep" "$c" || ! has_item "$installed" "$c"; then
      kept_json+="${kept_json:+,}\"uninstall_$c\""
    fi
  done
  if [ "$failed" = 1 ]; then rc=1; else rc=0; fi
  printf '%s\n' '# 卸载报告' '- marker: STUB-REPORT-MARKER' > "$dir/report.md"
  emit "{\"v\":1,\"type\":\"result\",\"exit_code\":$rc,\"report_path\":\"$dir/report.md\",\"log_path\":\"$dir/stub.log\",\"addresses\":{},\"extension_values\":{\"gateway\":\"\",\"tts\":\"\",\"client_id\":\"dct-extension\"},\"transcript_json\":\"\",\"kept\":[$kept_json],\"failed\":[$failed_json]}"
  emit "{\"v\":1,\"type\":\"end\",\"rc\":$rc}"
  exit $rc
fi

printf '{"v":1,"type":"hello","action":"%s"}\n' "$action"
case "$action" in
  detect)
    printf '%s\n' '{"v":1,"type":"items","id":"os","label":"操作系统","value":"stub-os","state":"ok","reason":""}'
    printf '%s\n' '{"v":1,"type":"items","id":"gpu","label":"显卡","value":"MetaX N260 × 2 张","state":"warn","reason":"测试"}'
    printf '%s\n' '{"v":1,"type":"items","id":"tts","label":"TTS 语音包","value":"需先将交付包 voice/nanobot-tts-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/（默认目录 /opt/nanobot-tts-linux-x64-metax-v0.4.2）","state":"warn","reason":"仅测 main+extras 时可不勾选；解压后参数页目录校验才会通过"}'
    printf '%s\n' '{"v":1,"type":"items","id":"asr","label":"ASR 语音包","value":"需先将交付包 voice/nanobot-asr-linux-x64-metax-v0.4.2.tar.gz 解压到 /opt/（默认目录 /opt/nanobot-asr-linux-x64-metax-v0.4.2）","state":"warn","reason":"仅测 main+extras 时可不勾选；解压后参数页目录校验才会通过；模型与厂商镜像需另行预置"}'
    printf '%s\n' '{"v":1,"type":"components","id":"main","ok":true,"reason":""}'
    printf '%s\n' '{"v":1,"type":"components","id":"asr","ok":false,"reason":"ASR 需要 docker"}'
    printf '%s\n' '{"v":1,"type":"defaults","defaults":{"prefix":"/home/installer/dct-ai","data_dir":"/home/installer/dct-ai/data","gw_port":"18790","ws_port":"8765","tts_dir":"/opt/nanobot-tts-linux-x64-metax-v0.4.2","tts_port":"8081","tts_host":"127.0.0.1","asr_dir":"/opt/nanobot-asr-linux-x64-metax-v0.4.2","asr_model_dir":"/data/models/Qwen3-ASR-0.6B","asr_gpu":"1","asr_port":"9100","resident_mode":"manual"}}'
    printf '%s\n' '{"v":1,"type":"end","rc":0}'
    ;;
  validate)
    if [ "$(cat "$dir/validate_mode" 2>/dev/null || echo default)" = ok ]; then
      for field in prefix data_dir gw_port ws_port tts_dir tts_port tts_host asr_dir asr_model_dir asr_gpu asr_port resident_mode lan_mode components; do
        emit "{\"v\":1,\"type\":\"field\",\"field\":\"$field\",\"ok\":true,\"reason\":\"\"}"
      done
      emit '{"v":1,"type":"end","rc":0}'
    else
      printf '%s\n' '{"v":1,"type":"field","field":"gw_port","ok":false,"reason":"无效端口：0"}'
      printf '%s\n' '{"v":1,"type":"field","field":"prefix","ok":true,"reason":""}'
      printf '%s\n' '{"v":1,"type":"end","rc":1}'
    fi
    ;;
  *)
    printf '%s\n' '{"v":1,"type":"end","rc":2}'
    ;;
esac
exit 0
