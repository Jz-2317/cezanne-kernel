#!/usr/bin/env python3
# 从 CI 编译日志里提取报错文件，映射成树内真实路径，追加进 revert_list.txt。
# 用法: python3 update_revert_list.py <log> <kernel_tree> <revert_list>
import os, re, sys

log = sys.argv[1]
tree = sys.argv[2]
lst = sys.argv[3]

files = []
for ln in open(log, encoding='utf-8', errors='replace'):
    m = re.search(r'Z ([^:]+):(\d+):\d+: (?:fatal )?error:', ln.rstrip())
    if m:
        files.append(m.group(1))
uniq = sorted(set(files))
print('日志里报错文件', len(uniq))

index = {}
for dp, ds, fs in os.walk(tree):
    ds[:] = [d for d in ds if d in ('.git',) and False or d != '.git']
    for fn in fs:
        p = os.path.join(dp, fn)
        rel = os.path.relpath(p, tree).replace('\\', '/')
        index.setdefault(fn, []).append(rel)

known = set()
if os.path.exists(lst):
    known = {l.strip() for l in open(lst, encoding='utf-8') if l.strip() and not l.startswith('#')}

added = []
unresolved = []
for f in uniq:
    f = f.replace('\\', '/')
    if f in known or f in added:
        continue
    if '/' in f and os.path.exists(os.path.join(tree, f)):
        added.append(f); continue
    base = os.path.basename(f)
    cands = index.get(base, [])
    if len(cands) == 1:
        added.append(cands[0])
    elif cands:
        # 多个同名文件：优先 arch/arm64 / kernel / drivers 前缀
        pref = [c for c in cands if c.startswith(('arch/arm64/', 'kernel/', 'mm/'))]
        added.append((pref or cands)[0])
    else:
        unresolved.append(f)

print('新增回退', len(added), '无法定位', len(unresolved))
for a in added: print('  +', a)
for u in unresolved: print('  ?', u)

if added and os.path.exists(lst):
    with open(lst, 'a', encoding='utf-8', newline='\n') as fh:
        for a in added:
            fh.write(a + '\n')
    print('已追加到', lst)