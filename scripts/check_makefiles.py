#!/usr/bin/env python3
# 校验内核树里所有 Makefile/Kbuild 的 ifeq/ifdef ... endif 是否配平。
# 打补丁最容易在这里出问题：一个 hunk 被拒，条件块就只剩半边。
import os, re, sys

root = sys.argv[1] if len(sys.argv) > 1 else 'kernel'
pat = re.compile(r'^(ifeq|ifneq|ifdef|ifndef)\b')
bad = []
n = 0
for dirpath, dirs, files in os.walk(root):
    dirs[:] = [d for d in dirs if d not in ('.git', 'out')]
    for fn in files:
        if fn not in ('Makefile', 'Kbuild'):
            continue
        p = os.path.join(dirpath, fn)
        n += 1
        depth = 0
        first_bad = None
        try:
            lines = open(p, encoding='utf-8', errors='replace').read().splitlines()
        except Exception as e:
            print('READFAIL', p, e)
            continue
        for i, ln in enumerate(lines, 1):
            s = ln.strip()
            if pat.match(s):
                depth += 1
            elif s.startswith('endif'):
                depth -= 1
                if depth < 0 and first_bad is None:
                    first_bad = i
        if depth != 0 or first_bad:
            bad.append((os.path.relpath(p, root), depth, first_bad, len(lines)))
print('scan %d makefiles, unbalanced %d' % (n, len(bad)))
for p, d, fb, ln in bad:
    print('  depth=%+d first_bad_endif=%s lines=%d  %s' % (d, fb, ln, p))
sys.exit(1 if bad else 0)