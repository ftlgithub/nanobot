#!/bin/bash
# Bundle assembler — 把各个分包构建产物收敛成可分发的整包目录。
#
# 定位：build.sh / build-extras.sh / build-stt.sh / build-tts.sh 负责"造包"，
# 本脚本负责"组包"：同步四个 tarball → 重写 SHA256SUMS → 刷新 README 尺寸 →
# 生成 bundle.json（机器可读的配套清单）→ 重打外层整包。幂等：无变化时秒退。
#
# 用法：
#   packaging/build-bundle.sh [--dest DIR] [--check] [--skip-repack]
#     --dest DIR     分发包目录（默认 $BUNDLE_DIR 或仓库外的 dacent-ai-tarball 位置）
#     --check        只校验：分发目录与构建产物是否一致，不一致则 exit 1，不写任何文件
#     --skip-repack  只同步文件+清单，不重打外层整包
set -euo pipefail

export COPYFILE_DISABLE=1
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSION="$(grep -E '^version' pyproject.toml | head -1 | cut -d'"' -f2)"
DEST="${BUNDLE_DIR:-$HOME/Documents/workspace/build/dacent-ai-tarball/nanobot-macos-bundle-v${VERSION}}"
CHECK=0
SKIP_REPACK=0
while [ $# -gt 0 ]; do
  case "$1" in
    --dest) DEST="${2:?--dest 需要目录}"; shift 2;;
    --dest=*) DEST="${1#--dest=}"; shift;;
    --check) CHECK=1; shift;;
    --skip-repack) SKIP_REPACK=1; shift;;
    *) echo "usage: $0 [--dest DIR] [--check] [--skip-repack]" >&2; exit 1;;
  esac
done

[ -d "$DEST" ] || { echo "分发目录不存在: $DEST（用 --dest 指定）" >&2; exit 1; }

# 成员表：文件名 → 仓库内构建产物（精确路径，不 glob，避免扫到解包目录）
members="nanobot-offline-macos-arm64-v${VERSION}.tar.gz|packaging/build/macos-arm64/nanobot-offline-macos-arm64-v${VERSION}.tar.gz
nanobot-extras-v${VERSION}.tar.gz|packaging/build/extras/nanobot-extras-v${VERSION}.tar.gz
nanobot-stt-macos-arm64-v${VERSION}.tar.gz|packaging/build/stt/nanobot-stt-macos-arm64-v${VERSION}.tar.gz
nanobot-tts-macos-arm64-v${VERSION}.tar.gz|packaging/build/tts/macos-arm64/nanobot-tts-macos-arm64-v${VERSION}.tar.gz"

sha_of() { shasum -a 256 "$1" | cut -d' ' -f1; }
human_size() {
  local b="$1"
  if [ "$b" -ge 1073741824 ]; then awk "BEGIN{printf \"%.2f GB\", $b/1073741824}";
  elif [ "$b" -ge 1048576 ]; then awk "BEGIN{printf \"%.1f MB\", $b/1048576}";
  elif [ "$b" -ge 1024 ]; then awk "BEGIN{printf \"%.0f KB\", $b/1024}";
  else echo "${b} B"; fi
}
# 从成员包内取 BUILD-INFO.txt 的 source_commit（没有则空）
member_commit() {
  local top
  top="$(tar -tzf "$1" 2>/dev/null | head -1 | cut -d/ -f1)" || return 0
  tar -xzf "$1" -O "$top/BUILD-INFO.txt" 2>/dev/null \
    | grep -E '^source_commit' | cut -d' ' -f2 || true
}

CHANGED=0
STATUS_LINES=""
BUNDLE_JSON_MEMBERS=""
while IFS='|' read -r name src; do
  [ -f "$src" ] || { echo "构建产物缺失: $src（先跑对应的 build*.sh）" >&2; exit 1; }
  src_hash="$(sha_of "$src")"
  if [ -f "$DEST/$name" ] && [ "$(sha_of "$DEST/$name")" = "$src_hash" ]; then
    st="kept"
  else
    st="updated"
    if [ "$CHECK" = "1" ]; then
      echo "漂移: $DEST/$name 与 $src 不一致"; CHANGED=1
    else
      cp "$src" "$DEST/$name"; CHANGED=1
    fi
  fi
  STATUS_LINES="${STATUS_LINES}  [$st] $name  $src_hash"$'\n'
  size="$(stat -f%z "$src")"
  commit="$(member_commit "$src")"
  [ -n "$commit" ] && commit="\"$commit\"" || commit="null"
  BUNDLE_JSON_MEMBERS="${BUNDLE_JSON_MEMBERS}    {\"file\": \"$name\", \"bytes\": $size, \"size\": \"$(human_size "$size")\", \"sha256\": \"$src_hash\", \"source\": \"$src\", \"source_commit\": $commit},"$'\n'
done <<< "$members"

# ---- SHA256SUMS（文件名排序，固定格式） ----
TMPD="$(mktemp -d)"; trap 'rm -rf "$TMPD"' EXIT
while IFS='|' read -r name src; do
  echo "$(sha_of "${DEST:-}/$name" 2>/dev/null || sha_of "$src")  $name"
done <<< "$members" | sort -k2 > "$TMPD/SHA256SUMS.new"
if [ ! -f "$DEST/SHA256SUMS" ] || ! cmp -s "$TMPD/SHA256SUMS.new" "$DEST/SHA256SUMS"; then
  if [ "$CHECK" = "1" ]; then echo "漂移: SHA256SUMS 待更新"; CHANGED=1
  else cp "$TMPD/SHA256SUMS.new" "$DEST/SHA256SUMS"; CHANGED=1; fi
fi

# ---- bundle.json（配套清单；比较时忽略 generated_at） ----
{
echo "{"
echo "  \"bundle\": \"$(basename "$DEST")\","
echo "  \"version\": \"$VERSION\","
echo "  \"platform\": \"macos-arm64\","
echo "  \"generated_at\": \"$(date -u +%Y-%m-%dT%H:%M:%SZ)\","
echo "  \"generator\": \"packaging/build-bundle.sh\","
echo "  \"members\": ["
printf '%s' "$BUNDLE_JSON_MEMBERS" | sed '$ s/,$//'
echo "  ]"
echo "}"
} > "$TMPD/bundle.json.new"
if [ ! -f "$DEST/bundle.json" ] \
  || ! diff -q <(grep -v generated_at "$TMPD/bundle.json.new") <(grep -v generated_at "$DEST/bundle.json" 2>/dev/null) >/dev/null; then
  if [ "$CHECK" = "1" ]; then echo "漂移: bundle.json 待更新"; CHANGED=1
  else cp "$TMPD/bundle.json.new" "$DEST/bundle.json"; CHANGED=1; fi
fi

# ---- README.md 尺寸列（只碰含成员文件名的表格行第三列；内容不变不落盘） ----
if [ -f "$DEST/README.md" ]; then
  cp "$DEST/README.md" "$TMPD/README.patched"
  while IFS='|' read -r name src; do
    size="$(stat -f%z "$src")"; hs="$(human_size "$size")"
    python3 - "$TMPD/README.patched" "$name" "$hs" <<'EOF'
import sys
path, fname, hs = sys.argv[1], sys.argv[2], sys.argv[3]
out = []
for line in open(path):
    if fname in line and line.startswith('|'):
        cells = line.rstrip('\n').split('|')
        if len(cells) >= 4:
            cells[3] = f' {hs} '
            line = '|'.join(cells) + '\n'
    out.append(line)
open(path, 'w').writelines(out)
EOF
  done <<< "$members"
  if ! cmp -s "$TMPD/README.patched" "$DEST/README.md"; then
    if [ "$CHECK" = "1" ]; then echo "漂移: README.md 尺寸待更新"; CHANGED=1
    else cp "$TMPD/README.patched" "$DEST/README.md"; fi
  fi
fi

printf '%s' "$STATUS_LINES"

# ---- 外层整包（有变化、或目录内有比它新的文件时才重打） ----
OUTER_PARENT="$(dirname "$DEST")"; OUTER_BASE="$(basename "$DEST")"
OUTER="$OUTER_PARENT/$OUTER_BASE.tar.gz"
STALE=0
[ -f "$OUTER" ] || STALE=1
if [ "$STALE" = "0" ] && [ -n "$(find "$DEST" -name .DS_Store -prune -o -type f -newer "$OUTER" -print -quit)" ]; then
  STALE=1
  [ "$CHECK" = "1" ] && echo "漂移: 分发目录有比整包新的文件，整包待重打" || true
  [ "$CHECK" = "1" ] && CHANGED=1 || true
fi
if [ "$CHECK" = "1" ]; then
  if [ "$CHANGED" = "1" ]; then echo "CHECK: 分发目录与构建产物不一致"; exit 1; fi
  echo "CHECK: 一致，无漂移"; exit 0
fi
if [ "$CHANGED" = "0" ] && [ "$STALE" = "0" ]; then
  echo "无变化，跳过重打 ${OUTER_BASE}.tar.gz"
elif [ "$SKIP_REPACK" = "1" ]; then
  echo "按 --skip-repack 跳过重打"
else
  (cd "$OUTER_PARENT" && tar -czf "$OUTER_BASE.new.tar.gz" "$OUTER_BASE")
  tar -xzf "$OUTER_PARENT/$OUTER_BASE.new.tar.gz" -O "$OUTER_BASE/SHA256SUMS" \
    | diff -q "$DEST/SHA256SUMS" - >/dev/null \
    || { echo "整包校验失败，保留旧包" >&2; exit 1; }
  mv "$OUTER_PARENT/$OUTER_BASE.new.tar.gz" "$OUTER_PARENT/$OUTER_BASE.tar.gz"
  echo "已重打 ${OUTER_BASE}.tar.gz ($(du -h "$OUTER_PARENT/$OUTER_BASE.tar.gz" | cut -f1))"
fi
echo "done."
