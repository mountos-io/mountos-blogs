#!/bin/bash
# tracedriver.sh : 3 runs of object, 3 of block, 3 local-disk references, root. Env: /root/volobj.env, /root/volblk.env.
D=/var/tmp/traceout; mkdir -p $D
echo "trace driver start $(date -u +%FT%TZ)"
git --version >$D/git-version.txt 2>&1
capture-machine.sh /var/tmp/capture-trace >/dev/null 2>&1
for cell in obj blk; do
  case $cell in obj) E=/root/volobj.env ;; blk) E=/root/volblk.env ;; esac
  for r in 1 2 3; do
    ENVF=$E traceclone.sh "trace-go-$cell-excl-wb" $cell "trace-go-$cell-excl-wb-r$r"
  done
done
for r in 1 2 3; do
  traceclone.sh "trace-go-local" local "trace-go-local-r$r"
done
echo "trace driver done $(date -u +%FT%TZ)"
