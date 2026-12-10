#!/bin/sh
# ---------------------------------------------------------------------------
# 逐文件三路合并：把小米 cezanne 的改动 rebase 到上游 4.14.357 上。
#   base   = 上游 4.14.186（/tmp/u186）
#   ours   = 上游 4.14.357（OpenELA tag）
#   theirs = 小米 cezanne-r-oss 4.14.186（kernel.orig）
#
# 冲突策略（2026-12-10 修）：
#   普通代码文件冲突 → 取上游 357（与 357 头文件自洽，避免 no member/implicit declaration）
#   构建机制文件冲突 → 取小米版！因为 CONFIG_LTO_CLANG / CFI_CLANG / recordmcount 的
#     LTO 改造是小米 backport 的，上游 4.14 根本没有；取上游会把 LTO/CFI 整段删掉，
#     而 vendor .ko 依赖 __cfi_slowpath，没有 CFI 就全部拒载。
# ---------------------------------------------------------------------------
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
  log "下载上游 4.14.186 源码（合并基线）"
  if [ ! -s /tmp/u186.tar.xz ]; then
    curl -fsSL --retry 5 --retry-delay 3 -o /tmp/u186.tar.xz \
      https://cdn.kernel.org/pub/linux/kernel/v4.x/linux-4.14.186.tar.xz
  fi
  mkdir -p "$U186"
  tar -xJf /tmp/u186.tar.xz -C "$U186" --strip-components=1
fi

# 上游 357 整棵树一次性落盘（用 git archive 一次取全部 blob）
# 之前用逐文件 git show，fs/ 这种上千文件的目录要发上千次网络请求，一步十几分钟。
U357=${U357:-/tmp/u357}
if [ ! -f "$U357/Makefile" ]; then
  log "上游 4.14.357 树落盘（git archive，一次取完）"
  rm -rf "$U357"
  mkdir -p "$U357"
  git -C "$OE" archive --format=tar "$TAG" | tar -x -C "$U357"
  log "上游 357 树: $(du -sh "$U357" | cut -f1)"
fi

# 构建机制类文件：冲突时保留小米版（LTO/CFI/链接脚本/配置项）
is_build_machinery() {
  case "$1" in
    Kconfig|*Kconfig) return 0 ;;
    */Kconfig) return 0 ;;
    include/asm-generic/vmlinux.lds.h) return 0 ;;
    *vmlinux.lds.S) return 0 ;;
    *.lds) return 0 ;;
    scripts/*) return 0 ;;
    kernel/module.c) return 0 ;;
    *) return 1 ;;
  esac
}

ok=0; up=0; mi=0; missing=0
while IFS= read -r f || [ -n "$f" ]; do
  case "$f" in ''|'#'*) continue ;; esac
  if [ ! -f "$U186/$f" ] || [ ! -f "$ORIG_DIR/$f" ]; then
    echo "  [miss] $f"; missing=$((missing+1)); continue
  fi
  cp "$U357/$f" /tmp/_ours 2>/dev/null || { echo "  [tag-miss] $f"; missing=$((missing+1)); continue; }
  cp "$U186/$f" /tmp/_base
  cp "$ORIG_DIR/$f" /tmp/_theirs
  if git merge-file -p /tmp/_ours /tmp/_base /tmp/_theirs > /tmp/_merged 2>/dev/null; then
    cp /tmp/_merged "$KERNEL_DIR/$f"; ok=$((ok+1))
  else
    if is_build_machinery "$f"; then
      cp /tmp/_theirs "$KERNEL_DIR/$f"; mi=$((mi+1))
      echo "  [conflict→小米(构建机制)] $f"
    else
      cp /tmp/_ours "$KERNEL_DIR/$f"; up=$((up+1))
      echo "  [conflict→上游] $f"
    fi
  fi
done < "$LIST"

log "三路合并完成：干净 $ok，冲突→上游 $up，冲突→小米 $mi，缺失 $missing"

# 结果校验：LTO/CFI 必须还在，否则 vendor .ko 会拒载
for sym in LTO_CLANG CFI_CLANG; do
  if grep -q "config $sym" "$KERNEL_DIR/arch/Kconfig" 2>/dev/null; then
    echo "  [ok] arch/Kconfig 保留 $sym"
  else
    echo "  [warn] arch/Kconfig 里没有 $sym —— LTO/CFI 可能丢了"
  fi
done

# ---- 2026-12-10 追加：两张强制名单（合并不动它们）----
# force_upstream：小米版与 357 头必然打架的核心文件 → 直接取上游 357
# force_mi      ：小米专有文件/头 → 直接保留小米版
SELF_ROOT=$(cd "$(dirname "$0")/.." && pwd)
FU=${FU:-$SELF_ROOT/scripts/force_upstream_list.txt}
FM=${FM:-$SELF_ROOT/scripts/force_mi_list.txt}

if [ -f "$FU" ]; then
  n=0
  while IFS= read -r f || [ -n "$f" ]; do
    case "$f" in ''|'#'*) continue ;; esac
    case "$f" in
      */)
        cnt=0
        while IFS= read -r p; do
          [ -n "$p" ] || continue
          if [ -f "$U357/$p" ]; then
            mkdir -p "$(dirname "$KERNEL_DIR/$p")"; cp "$U357/$p" "$KERNEL_DIR/$p"; cnt=$((cnt+1))
          fi
        done <<EOF_FUL
$(cd "$U357" && find "$f" -type f 2>/dev/null)
EOF_FUL
        echo "  [FU-dir] $f -> $cnt 个文件"; n=$((n+cnt))
        ;;
      *)
        if [ -f "$U357/$f" ]; then
          mkdir -p "$(dirname "$KERNEL_DIR/$f")"; cp "$U357/$f" "$KERNEL_DIR/$f"; n=$((n+1))
        else echo "  [FU-miss] $f"; fi
        ;;
    esac
  done < "$FU"
  log "强制取上游 357：$n 个文件"
fi

if [ -f "$FM" ]; then
  n=0
  while IFS= read -r f || [ -n "$f" ]; do
    case "$f" in ''|'#'*) continue ;; esac
    case "$f" in
      */)
        # 目录：整棵子树保留小米版（同一子系统的 .c 与 .h 必须同代）
        if [ -d "$ORIG_DIR/$f" ]; then
          cnt=0
          while IFS= read -r p; do
            mkdir -p "$(dirname "$KERNEL_DIR/$p")"
            cp "$ORIG_DIR/$p" "$KERNEL_DIR/$p"
            cnt=$((cnt+1))
          done <<EOF_DIR
$(cd "$ORIG_DIR" && find "$f" -type f)
EOF_DIR
          echo "  [FM-dir] $f -> $cnt 个文件"
          n=$((n+cnt))
        else echo "  [FM-dir miss] $f"; fi
        ;;
      *)
        if [ -f "$ORIG_DIR/$f" ]; then
          mkdir -p "$(dirname "$KERNEL_DIR/$f")"; cp "$ORIG_DIR/$f" "$KERNEL_DIR/$f"; n=$((n+1))
        else echo "  [FM-miss] $f"; fi
        ;;
    esac
  done < "$FM"
  log "强制保留小米版：$n 个文件"
fi
