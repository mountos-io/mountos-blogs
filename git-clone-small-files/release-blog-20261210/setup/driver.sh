#!/bin/bash
# driver.sh CLIENT : full sequence on a client. Run as root with nohup. Obj env /root/volobj.env, blk env /root/volblk.env (optional).
C=${1:?client name}; D=/var/tmp/out
mkdir -p $D
echo "driver start $(date -u +%FT%TZ)"
capture-machine.sh /var/tmp/capture-$C >/dev/null 2>&1
sample-start.sh /var/tmp/metrics-$C
export REPO=go
for cell in "obj excl wb" "obj excl nowb" "obj shared wb" "obj shared nowb" "blk excl wb" "blk shared wb"; do
  set -- $cell
  [ "$1" = blk ] && [ ! -f /root/volblk.env ] && continue
  case $1 in obj) E=/root/volobj.env ;; blk) E=/root/volblk.env ;; esac
  ENVF=$E proof.sh "$C-$1-$2-$3" $1 $2 $3 /var/tmp/path-proof-$C
done
for repo in go k8s; do
  echo "matrix $repo start $(date -u +%FT%TZ)"
  matrix3.sh $repo $C /root/volobj.env 5 >$D/matrix-$C-$repo.log 2>&1
  echo "matrix $repo end $(date -u +%FT%TZ)"
done
sample-stop.sh /var/tmp/metrics-$C >/dev/null 2>&1
echo "driver done $(date -u +%FT%TZ)"
