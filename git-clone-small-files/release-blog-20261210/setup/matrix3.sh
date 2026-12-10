#!/bin/bash
# Usage (root on a client): matrix3.sh REPO CLIENT OBJENV ROUNDS   e.g. matrix3.sh go gcp /root/vol13.env 5
# Each round runs every cell once, then the local disk clone. Rounds interleave the cells.
REPO=$1; CLIENT=$2; OBJENV=$3; ROUNDS=${4:-5}; export REPO
mkdir -p /var/tmp/out; BATCH=$(date -u +b%m%d%H%M)
for r in $(seq 1 $ROUNDS); do
  for cell in "obj excl wb" "obj excl nowb" "obj shared wb" "obj shared nowb" "blk excl wb" "blk shared wb" "local x x"; do
    set -- $cell
    case $1 in obj) E=$OBJENV ;; blk) E=/root/volblk.env ;; *) E= ;; esac
    ENVF=$E /usr/local/bin/clonetest3.sh "$REPO-$CLIENT-$1-$2-$3" $1 $2 $3 "$REPO-$CLIENT-$1-$2-$3-$BATCH-r$r" || echo "CELL FAILED $CLIENT-$1-$2-$3-r$r"
  done
done
echo MATRIX_DONE
