#!/usr/bin/env python3
"""Print the cells of the run table (durable, clone, sync seconds per run) from matrix logs.

Usage: runs-from-logs.py <matrix-log> [<matrix-log> ...]
Reads the RUN lines that clonetest3.sh writes and groups them by cell, in run order.
"""
import re
import sys

ORDER = [
    ('local-x-x', 'local', False, False),
    ('obj-shared-nowb', 'object', False, False),
    ('obj-shared-wb', 'object', False, True),
    ('blk-shared-wb', 'block', False, True),
    ('obj-excl-nowb', 'object', True, False),
    ('obj-excl-wb', 'object', True, True),
    ('blk-excl-wb', 'block', True, True),
]
RUN = re.compile(r'^RUN (\S+) \S+-r(\d+) clone=([\d.]+) sync=([\d.]+) DURABLE=([\d.]+) git_rc=0 sync_rc=0$')


def num(x):
  return str(float(x)).rstrip('0').rstrip('.') if '.' in x else x


for path in sys.argv[1:]:
  cells = {}
  for line in open(path):
    m = RUN.match(line.strip())
    if not m:
      continue
    label, rnd, clone, sync, durable = m.groups()
    cell = label.split('-', 2)[2]
    cells.setdefault(cell, []).append((int(rnd), clone, sync, durable))
  print(f'// {path}')
  for key, flow, excl, kc in ORDER:
    rows = sorted(cells[key])
    col = lambda i: ', '.join(num(r[i]) for r in rows)
    print(f"      {{ flow: '{flow}', exclusive: {str(excl).lower()}, kernelCache: {str(kc).lower()},\n"
          f"        runs: [{col(3)}],\n        clone: [{col(1)}],\n        sync: [{col(2)}] }},")
