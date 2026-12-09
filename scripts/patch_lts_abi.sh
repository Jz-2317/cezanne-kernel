#!/bin/sh
# ---------------------------------------------------------------------------
# 4.14.357 树的 ABI 放行补丁（两条，都只动 kernel/module.c）
#
# 1) vermagic：出厂 10 个 vendor .ko 写的是 4.14.186-<localversion>，
#    升到 4.14.357 后版本串必然不同 → same_magic() 直接 -ENOEXEC。
#    这里跳过「版本号本体」，只比较其后的 flags（SMP/preempt/mod_unload/
#    modversions/aarch64），让 186 的 .ko 能在 357 内核上加载。
#    为什么必须这么做：10 个模块里只有 connectivity/fpsgo 等少数有开源码，
#    wlan_drv_gen4m / bt_drv_6885 / gps_drv 等是闭源二进制，无法重编。
#
# 2) 符号 CRC：开源树与小米出货树的结构体布局本来就不一致（原厂 config 带
#    MIHW/MIGT/MILLET/DEBUG_KINFO 等私有开关），module_layout CRC 永远对不齐，
#    这里放行 CRC 校验（与 4.14.186 那条路线同一手法）。
#
# 用法：RELAX_MODVERSIONS=1 KERNEL_DIR=... sh scripts/patch_lts_abi.sh
# 幂等：重复执行不会二次修改
# ---------------------------------------------------------------------------
set -eu

log() { printf '\n==> %s\n' "$*"; }
die() { printf '[error] %s\n' "$*" >&2; exit 1; }

HERE=$(cd "$(dirname "$0")/.." && pwd)
KERNEL_DIR=${KERNEL_DIR:-$HERE/kernel}

[ -f "$KERNEL_DIR/kernel/module.c" ] || die "找不到 kernel/module.c: $KERNEL_DIR"

PY_BIN=python3
$PY_BIN -c "import sys" >/dev/null 2>&1 || PY_BIN=python
$PY_BIN - "$KERNEL_DIR" <<'PY'
import os, sys

root = sys.argv[1]
p = os.path.join(root, "kernel/module.c")
s = open(p, encoding="utf-8", errors="replace").read()
changed = 0

# ---- 1) vermagic：只比 flags ----
old_magic = (
    "\tif (has_crcs) {\n"
    "\t\tamagic += strcspn(amagic, \" \");\n"
    "\t\tbmagic += strcspn(bmagic, \" \");\n"
    "\t}\n"
    "\treturn strcmp(amagic, bmagic) == 0;\n"
)
new_magic = (
    "\tif (has_crcs) {\n"
    "\t\tamagic += strcspn(amagic, \" \");\n"
    "\t\tbmagic += strcspn(bmagic, \" \");\n"
    "\t}\n"
    "\t/* cezanne-port: 允许 4.14.186 出厂的 vendor .ko 在 4.14.357 内核上加载。\n"
    "\t * 跳过版本号本体，只比较其后的 flags（SMP/preempt/mod_unload/modversions/arch）。\n"
    "\t * 版本串差异不代表 ABI 不兼容：真正的 ABI 门槛是下面放行的符号 CRC。*/\n"
    "\tif (*amagic) {\n"
    "\t\tamagic += strcspn(amagic, \" \");\n"
    "\t\tbmagic += strcspn(bmagic, \" \");\n"
    "\t}\n"
    "\treturn strcmp(amagic, bmagic) == 0;\n"
)
if "cezanne-port: 允许 4.14.186 出厂" in s:
    print("  [ok]    vermagic 放行已存在")
elif old_magic in s:
    s = s.replace(old_magic, new_magic, 1)
    print("  [fix]   same_magic: 忽略版本号，只比 flags")
    changed += 1
else:
    print("  [warn]  same_magic 锚点没找到（内核改动？），需要人工核对")

# ---- 2) CRC 放行 ----
old_crc = (
    "\t/* Exporting module didn't supply crcs?  OK, we're already tainted. */\n"
    "\tif (!crc)\n\t\treturn 1;\n"
)
new_crc = (
    "\t/* Exporting module didn't supply crcs?  OK, we're already tainted. */\n"
    "\tif (!crc)\n\t\treturn 1;\n"
    "\n"
    "\t/* cezanne-port: 出货树带私有开关，符号 CRC 与开源树必然不一致。\n"
    "\t * 放行版本校验，否则原厂 vendor .ko 全部拒载。*/\n"
    "\treturn 1;\n"
)
if "cezanne-port: 出货树带私有开关" in s:
    print("  [ok]    CRC 放行已存在")
elif old_crc in s:
    s = s.replace(old_crc, new_crc, 1)
    print("  [fix]   check_version: 放行符号 CRC")
    changed += 1
else:
    print("  [warn]  check_version 锚点没找到")

if changed:
    open(p, "w", encoding="utf-8").write(s)
print("\n共修改 %d 处" % changed)
PY

# 结果校验：两条特征串必须都在
grep -q "cezanne-port: 允许 4.14.186 出厂" "$KERNEL_DIR/kernel/module.c" || die "vermagic 放行未生效"
grep -q "cezanne-port: 出货树带私有开关" "$KERNEL_DIR/kernel/module.c" || die "CRC 放行未生效"
log "ABI 放行补丁校验通过"