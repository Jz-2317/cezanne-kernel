#!/bin/sh
# 逐文件三路合并：上游 357 + 小米改动（base=上游 186, ours=上游 357, theirs=小米 186）
# 冲突时取上游 357（保证与 357 头文件自洽）。
set -eu

log() { printf '\n==> %s\n' "$*"; }

KERNEL_DIR=${KERNEL_DIR:-./kernel}
ORIG_DIR=${ORIG_DIR:-./kernel.orig}
LIST=${LIST:-./scripts/take_upstream_list.txt}
OE=${OE:-/tmp/patches-414y/openela}
TAG=${TAG:-v4.14.357-openela}
U186=${U186:-/tmp/u186}

[ -d "$ORIG_DIR" ] || { echo "[error] 缺 $ORIG_DIR"; exit 1; }
[ -d "$OE" ] || { echo "[error] 缺 OpenELA 仓库 $OE"; exit 1; }

if [ ! -f "$U186/Makefile" ]; then
  log "下载上游 4.14.186 源码（作为合并基线）"
  if [ ! -s /tmp/u186.tar.xz ]; then
    curl -fsSL --retry 5 --retry-delay 3 -o /tmp/u186.tar.xz \
      https://cdn.kernel.org/pub/linux/kernel/v4.x/linux-4.14.186.tar.xz
  fi
  mkdir -p "$U186"
  tar -xJf /tmp/u186.tar.xz -C "$U186" --strip-components=1
fi

ok=0; merged_with_conflict=0; missing=0
while IFS= read -r f || [ -n "$f" ]; do
  case "$f" in ''|'#'*) continue ;; esac
  if [ ! -f "$U186/$f" ] || [ ! -f "$ORIG_DIR/$f" ]; then
    echo "  [miss] $f"; missing=$((missing+1)); continue
  fi
  git -C "$OE" show "$TAG:$f" > /tmp/_ours 2>/dev/null || { echo "  [tag-miss] $f"; missing=$((missing+1)); continue; }
  cp "$U186/$f" /tmp/_base
  cp "$ORIG_DIR/$f" /tmp/_theirs
  if git merge-file -p /tmp/_ours /tmp/_base /tmp/_theirs > /tmp/_merged 2>/dev/null; then
    cp /tmp/_merged "$KERNEL_DIR/$f"; ok=$((ok+1))
  else
    cp /tmp/_ours "$KERNEL_DIR/$f"
    merged_with_conflict=$((merged_with_conflict+1))
    echo "  [conflict→上游] $f"
  fi
done < "$LIST"

log "三路合并完成：干净 $ok，冲突取上游 $merged_with_conflict，缺失 $missing"