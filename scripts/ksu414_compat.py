#!/usr/bin/env python3
"""KernelSU-Next 在 4.14 上的兼容补丁：摘掉 5.x 才有的 file_operations 回调。"""
import os, re, sys

root = sys.argv[1] if len(sys.argv) > 1 else "kernel"
fw = os.path.join(root, "KernelSU-Next", "kernel", "infra", "file_wrapper.c")
if not os.path.exists(fw):
    print("no file_wrapper.c, skip")
    sys.exit(0)

s = open(fw, encoding="utf-8").read()
if "_KSU414_COMPAT" in s:
    print("already patched")
    sys.exit(0)

hdr = (
    "/* _KSU414_COMPAT: KernelSU-Next on 4.14 */\n"
    "#include <linux/version.h>\n"
    "#if LINUX_VERSION_CODE < KERNEL_VERSION(4,16,0)\n"
    "#define __poll_t unsigned int\n"
    "#endif\n"
    "#ifndef REMAP_FILE_DEDUP\n"
    "#define REMAP_FILE_DEDUP (1 << 1)\n"
    "#endif\n"
)
s = hdr + s

# 摘掉 4.14 不存在的 file_operations 成员赋值（保留其余全部）
drop = re.compile(r"^\s*(p->ops|(?:\.))\s*\.?(iopoll|remap_file_range|fadvise)\s*=.*$\n", re.M)
s2, n = drop.subn("", s)
print("dropped ops assignments:", n)
open(fw, "w", encoding="utf-8", newline="\n").write(s2)