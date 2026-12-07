#!/usr/bin/env python3
"""Move the extra modules, and every module that needs one, into -extra-modules.

usage: split-modules.py <core moddir> <extra moddir> <extra-modules.list> <core-modules.list>
"""
import os
import sys


def names(path):
  with open(path) as f:
    for line in f:
      line = line.split("#", 1)[0].strip()
      if line:
        yield line


def modname(path):
  return os.path.basename(path).split(".ko")[0].replace("-", "_")


core_dir, extra_dir, extra_list, core_list = sys.argv[1:5]
dep = {}
with open(os.path.join(core_dir, "modules.dep")) as f:
  for line in f:
    mod, _, deps = line.partition(":")
    dep[mod.strip()] = deps.split()

prefixes = ["kernel/" + p.strip("/") + "/" for p in names(extra_list)]
for p in prefixes:
  if not any(m.startswith(p) for m in dep):
    sys.exit(f"extra-modules.list: no modules under {p}")
extra = {m for m in dep if m.startswith(tuple(prefixes))}
by_dir = len(extra)

pulled = []
changed = True
while changed:
  changed = False
  for m, ds in dep.items():
    if m not in extra and any(d in extra for d in ds):
      extra.add(m)
      pulled.append(m)
      changed = True

by_name = {modname(m): m for m in dep}
bad, absent = [], []
for n in names(core_list):
  n = n.replace("-", "_")
  if n not in by_name:
    absent.append(n)
  elif by_name[n] in extra:
    bad.append(by_name[n])

size = lambda ms: sum(os.path.getsize(os.path.join(core_dir, m)) for m in ms)
core = set(dep) - extra
print(f"split: {len(core)} core modules ({size(core) // 1024} KB), "
   f"{len(extra)} extra ({size(extra) // 1024} KB): {by_dir} by directory, "
   f"{len(pulled)} because they need one")
for m in sorted(pulled):
  print(f"  pulled into extras: {m}")
if absent:
  print("core-modules.list names not built as modules (built in or renamed): " + " ".join(sorted(absent)))
if bad:
  sys.exit("core-modules.list modules that would land in extras:\n  " + "\n  ".join(sorted(bad)))

for m in extra:
  os.renames(os.path.join(core_dir, m), os.path.join(extra_dir, m))
