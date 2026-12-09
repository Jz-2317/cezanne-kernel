#!/usr/bin/env python3
# 修复「零上下文 hunk 错位插入」造成的条件块不平衡。
#
# 实测案例：4.14.y 的 recordmcount 补丁在 Xiaomi 的 scripts/Makefile.build 里
# 只插进了 `ifndef CC_USING_RECORD_MCOUNT`（对应 endif 被 patch 拒掉），
# 于是 make 报 `missing 'endif'`，整棵树编不了。
#
# 做法：按 make 语义（跳过 tab 开头的 recipe 行）算条件块深度，
# 深度不为 0 时逐条删除错位插入的 ifndef 行，直到配平。
import os, re, sys

root = sys.argv[1] if len(sys.argv) > 1 else 'kernel'
p = os.path.join(root, 'scripts/Makefile.build')
if not os.path.exists(p):
    print('[skip] 不存在:', p)
    sys.exit(0)

OPEN = re.compile(r'^(ifeq|ifneq|ifdef|ifndef)\b')

def depth_of(lines):
    d = 0
    for ln in lines:
        if ln.startswith('\t'):
            continue
        s = ln.strip()
        if OPEN.match(s):
            d += 1
        elif s.startswith('endif'):
            d -= 1
    return d

lines = open(p, encoding='utf-8', errors='replace').read().splitlines(True)
d0 = depth_of(lines)
print('初始条件块深度 =', d0)
fixed = 0
while d0 != 0:
    idx = None
    for i, ln in enumerate(lines):
        if ln.strip() == 'ifndef CC_USING_RECORD_MCOUNT':
            idx = i
            break
    if idx is None:
        print('[warn] 深度仍不为 0，但没有可删的已知错位行')
        break
    del lines[idx]
    if idx < len(lines) and lines[idx].lstrip().startswith('#'):
        del lines[idx]
    fixed += 1
    d0 = depth_of(lines)
    print('删除错位 ifndef 后深度 =', d0)

if fixed:
    open(p, 'w', encoding='utf-8', newline='\n').write(''.join(lines))
print('修补 %d 处，最终深度 = %d' % (fixed, d0))
sys.exit(0 if d0 == 0 else 1)