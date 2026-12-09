#!/bin/sh
# ---------------------------------------------------------------------------
# 把「升到 4.14.357 后编译不过」的文件整份退回 4.14.186 原始版本。
#
# 为什么需要这步：
#   小米这棵树在 186 基础上改了大量代码，4.14.y 的补丁打到这些文件上会有一半
#   hunk 被拒（reject）。结果就是「某文件已经是 357 的写法，但它依赖的头/实现
#   还停在 186」——编译器立刻报 no member / implicit declaration / too many args。
#   实测一轮编译 60 个错误全部属于这一类。
#
# 做法：编译前先留一份原始树（kernel.orig），这里把出问题的文件从原始树复制回来。
# 单调收敛：每轮 CI 的报错文件补进 scripts/revert_list.txt 即可。
# ---------------------------------------------------------------------------
set -eu

log() { printf '\n==> %s\n' "$*"; }
die() { printf '[error] %s\n' "$*" >&2; exit 1; }

HERE=$(cd "$(dirname "$0")/.." && pwd)
KERNEL_DIR=${KERNEL_DIR:-$HERE/kernel}
ORIG_DIR=${ORIG_DIR:-$HERE/kernel.orig}
LIST=${LIST:-$HERE/scripts/revert_list.txt}

[ -d "$ORIG_DIR" ] || die "找不到原始树 $ORIG_DIR（编译前应先 cp -a kernel kernel.orig）"
[ -f "$LIST" ] || die "找不到清单 $LIST"

n=0; miss=0
while IFS= read -r f || [ -n "$f" ]; do
  case "$f" in ''|'#'*) continue ;; esac
  if [ ! -f "$ORIG_DIR/$f" ]; then
    echo "  [miss] 原始树里没有: $f"; miss=$((miss+1)); continue
  fi
  mkdir -p "$(dirname "$KERNEL_DIR/$f")"
  cp -f "$ORIG_DIR/$f" "$KERNEL_DIR/$f"
  n=$((n+1))
done < "$LIST"

log "已回退 $n 个文件到 4.14.186（缺失 $miss 个）"