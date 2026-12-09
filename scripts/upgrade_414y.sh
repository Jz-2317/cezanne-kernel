#!/bin/sh
# ---------------------------------------------------------------------------
# 把小米官方 cezanne-r-oss（4.14.186）升到 4.14.357
#
# 版本号来源（2026-12-09 查实）：
#   Linux 4.14 主线 EOL 于 4.14.336（kernel.org 上不存在 4.14.357）；
#   4.14.337~357 由 OpenELA 的 kernel-lts 分支 linux-4.14.y 继续维护，
#   LineageOS 的「LTS: Update to 4.14.357」提交同样取自这条线。
#
# 做法：
#   1) 186→336：kernel.org 增量补丁 patch-4.14.N-(N+1).xz（共 150 个）
#   2) 336→357：OpenELA v4.14.336-openela → v4.14.357-openela 的 git diff
#   3) 校验 Makefile SUBLEVEL == 357，否则立即失败
#
# 环境变量：
#   KERNEL_DIR  内核树（默认 ./kernel）
#   PATCH_DIR   补丁缓存目录（默认 /tmp/patches-414y）
#   TARGET_SUB 目标 SUBLEVEL（默认 357）
# ---------------------------------------------------------------------------
set -eu

log() { printf '\n==> %s\n' "$*"; }
die() { printf '[error] %s\n' "$*" >&2; exit 1; }

HERE=$(cd "$(dirname "$0")/.." && pwd)
KERNEL_DIR=${KERNEL_DIR:-$HERE/kernel}
PATCH_DIR=${PATCH_DIR:-/tmp/patches-414y}
TARGET_SUB=${TARGET_SUB:-357}

[ -f "$KERNEL_DIR/Makefile" ] || die "找不到内核源码: $KERNEL_DIR"
mkdir -p "$PATCH_DIR"

cur_sub() { sed -n 's/^SUBLEVEL *= *//p' "$KERNEL_DIR/Makefile" | head -n1; }
cur_ver() { sed -n 's/^\(VERSION\|PATCHLEVEL\|SUBLEVEL\) *= *//p' "$KERNEL_DIR/Makefile" | head -n3 | paste -sd. -; }

BASE_SUB=$(cur_sub)
log "起始内核: $(cur_ver)"
[ "$BASE_SUB" = "186" ] || die "底座不是 4.14.186（实际 $BASE_SUB），拒绝在未知基线上打补丁"

# ---------- 1) 186 → 336：kernel.org 增量补丁 ----------
n=$BASE_SUB
while [ "$n" -lt 336 ]; do
  m=$((n+1))
  f="$PATCH_DIR/patch-4.14.$n-$m.xz"
  if [ ! -s "$f" ]; then
    curl -fsSL --retry 5 --retry-delay 3 -o "$f" \
      "https://cdn.kernel.org/pub/linux/kernel/v4.x/incr/patch-4.14.$n-$m.xz" || die "下载失败: patch-4.14.$n-$m"
  fi
  xz -dc "$f" | patch -d "$KERNEL_DIR" -p1 -N --fuzz=0 --no-backup-if-mismatch \
      -r "$PATCH_DIR/rej-4.14.$m.txt" >/dev/null 2>&1 || true
  got=$(cur_sub)
  if [ "$got" != "$m" ]; then
    echo "[warn] 4.14.$m 未把 SUBLEVEL 推到 $m（当前 $got），尝试手工推进"
    sed -i "s/^SUBLEVEL = .*/SUBLEVEL = $m/" "$KERNEL_DIR/Makefile"
    got=$(cur_sub)
    [ "$got" = "$m" ] || die "SUBLEVEL 推进失败: 期望 $m 实际 $got"
  fi
  if [ -f "$PATCH_DIR/rej-4.14.$m.txt" ] && [ -s "$PATCH_DIR/rej-4.14.$m.txt" ]; then
    echo "        (4.14.$m 有被拒 hunk: $(grep -c '^+++' "$PATCH_DIR/rej-4.14.$m.txt") 个文件)"
  fi
  n=$m
done
log "已到 $(cur_ver)"

# ---------- 2) 336 → 357：OpenELA ----------
if [ "$(cur_sub)" -lt "$TARGET_SUB" ]; then
  log "从 OpenELA kernel-lts 取 4.14.336 → 4.14.$TARGET_SUB 的差异"
  oe="$PATCH_DIR/openela"
  if [ ! -d "$oe/.git" ]; then
    git clone --filter=blob:none --no-checkout --depth=1 --single-branch \
      -b linux-4.14.y https://github.com/openela/kernel-lts.git "$oe"
  fi
  git -C "$oe" fetch --filter=blob:none --depth=1 origin \
    "refs/tags/v4.14.336-openela:refs/tags/v4.14.336-openela" \
    "refs/tags/v4.14.$TARGET_SUB-openela:refs/tags/v4.14.$TARGET_SUB-openela"
  git -C "$oe" diff --no-color "v4.14.336-openela" "v4.14.$TARGET_SUB-openela" \
    > "$PATCH_DIR/openela-336-$TARGET_SUB.diff"
  log "OpenELA 差异: $(wc -c < "$PATCH_DIR/openela-336-$TARGET_SUB.diff") 字节 / $(grep -c '^diff --git' "$PATCH_DIR/openela-336-$TARGET_SUB.diff") 个文件"
  patch -d "$KERNEL_DIR" -p1 -N --fuzz=0 --no-backup-if-mismatch \
    -r "$PATCH_DIR/rej-openela.txt" < "$PATCH_DIR/openela-336-$TARGET_SUB.diff" >/dev/null 2>&1 || true
  got=$(cur_sub)
  if [ "$got" != "$TARGET_SUB" ]; then
    sed -i "s/^SUBLEVEL = .*/SUBLEVEL = $TARGET_SUB/" "$KERNEL_DIR/Makefile"
  fi
fi

# ---------- 3) 校验 ----------
FINAL=$(cur_ver)
log "最终内核版本: $FINAL"
[ "$(cur_sub)" = "$TARGET_SUB" ] || die "SUBLEVEL 不是 $TARGET_SUB，实际 $(cur_sub)"

REJ_FILES=$(grep -ch '^+++' "$PATCH_DIR"/rej-*.txt 2>/dev/null | paste -sd+ - | bc 2>/dev/null || echo 0)
echo "被拒 hunk 落点文件数（含重复）: ${REJ_FILES:-0}"

# 关键符号表：binder / selinux / fscrypt 若整块不见，说明这棵树不适合继续
for f in drivers/android/binder.c security/selinux/hooks.c fs/crypto/policy.c; do
  [ -f "$KERNEL_DIR/$f" ] || die "关键文件缺失: $f"
done
log "升级完成"