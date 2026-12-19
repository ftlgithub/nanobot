#!/bin/bash
# Stub driver for packaging/webui/tests/test_http.py.
#
# Stands in for install-stack.sh --driver: records argv and the environment it
# received, emits v1 NDJSON for detect/validate, and switches behavior through
# $STUB_DIR/mode (normal, sleep, garbage).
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

printf '{"v":1,"type":"hello","action":"%s"}\n' "$action"
case "$action" in
  detect)
    printf '%s\n' '{"v":1,"type":"items","id":"os","label":"操作系统","value":"stub-os","state":"ok","reason":""}'
    printf '%s\n' '{"v":1,"type":"items","id":"gpu","label":"沐曦卡","value":"2 张","state":"warn","reason":"测试"}'
    printf '%s\n' '{"v":1,"type":"components","id":"main","ok":true,"reason":""}'
    printf '%s\n' '{"v":1,"type":"components","id":"asr","ok":false,"reason":"ASR 需要 docker"}'
    printf '%s\n' '{"v":1,"type":"end","rc":0}'
    ;;
  validate)
    printf '%s\n' '{"v":1,"type":"field","field":"gw_port","ok":false,"reason":"无效端口：0"}'
    printf '%s\n' '{"v":1,"type":"field","field":"prefix","ok":true,"reason":""}'
    printf '%s\n' '{"v":1,"type":"end","rc":1}'
    ;;
  *)
    printf '%s\n' '{"v":1,"type":"end","rc":2}'
    ;;
esac
exit 0
