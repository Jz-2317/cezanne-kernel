#!/usr/bin/env python3
"""KernelSU-Next → 4.14 兼容补丁（file_wrapper 的 5.x file_operations 字段）。"""
import os, re, sys

root = sys.argv[1] if len(sys.argv) > 1 else "kernel"
fw = os.path.join(root, "KernelSU-Next", "kernel", "infra", "file_wrapper.c")
if not os.path.exists(fw):
    print("no file_wrapper.c, skip")
    sys.exit(0)

src = open(fw, encoding="utf-8").read()
if "_KSU414_COMPAT" in src:
    print("already patched")
    sys.exit(0)

drops = ["iopoll", "remap_file_range", "fadvise"]

def drop_func(text, name):
    """从函数定义行到匹配的右括号整段删除。"""
    m = re.search(r"^[^\n]*\b%s\s*\([^;]*?\)\s*\{" % re.escape(name), text, re.M | re.S)
    if not m:
        return text, False
    start = m.start()
    i = text.index("{", m.start() if m.start() else 0)
    depth = 0
    while i < len(text):
        if text[i] == "{": depth += 1
        elif text[i] == "}":
            depth -= 1
            if depth == 0:
                end = i + 1
                break
        i += 1
    else:
        return text, False
    return text[:start] + text[end:], True

removed = []
for fn in ("ksu_wrapper_iopoll", "ksu_wrapper_remap_file_range", "ksu_wrapper_fadvise"):
    src, ok = drop_func(src, fn)
    removed.append(f"{fn}:{ok}")

# 赋值行：p->ops.X = ... / .X = ... / p->ops.mmap_supported_flags
pat = re.compile(r"^\s*[^=\n]*\.(?:%s|mmap_supported_flags)\s*=[^\n]*\n" % "|".join(drops), re.M)
src, n = pat.subn("", src)

hdr = (
    "/* _KSU414_COMPAT */\n"
    "#include <linux/version.h>\n"
    "#if LINUX_VERSION_CODE < KERNEL_VERSION(4,16,0)\n"
    "#define __poll_t unsigned int\n"
    "#endif\n"
    "#ifndef REMAP_FILE_DEDUP\n"
    "#define REMAP_FILE_DEDUP (1 << 1)\n"
    "#endif\n"
)
open(fw, "w", encoding="utf-8", newline="\n").write(hdr + src)
print("funcs:", ", ".join(removed), "| assignments dropped:", n)