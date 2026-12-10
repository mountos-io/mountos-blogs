#!/bin/bash
# Usage (root on a client): clonetest3.sh LABEL FLOW MODE WB RUNID
#   FLOW = obj | blk | local      MODE = excl | shared      WB = wb | nowb   (MODE and WB ignored for local)
# Env: ENVF = volume env file (obj and blk).
# One clone of REPO (go or k8s, pinned) on a fresh mount with a fresh disk cache dir and a cold page cache.
# DURABLE = clone start to `mountos sync` return (local: to `sync` return).
# Never passes --metrics or -d. The mount command line and mountinfo are saved as proof of the flags.
LABEL=$1; FLOW=$2; MODE=$3; WB=$4; RUN=$5
BIN=/usr/local/bin/mountos
REPO=${REPO:?set REPO (go or k8s)}
SRC=/var/tmp/src/$REPO.git
LOCALDIR=${LOCALDIR:-/var/tmp/localdisk}
MP=/mnt/cl
OUT=/var/tmp/out/$RUN; mkdir -p "$OUT"
CACHE=/var/tmp/mcache-$RUN
EXTRA="--no-io-uring"
[ "$MODE" = excl ] && EXTRA="$EXTRA --exclusive /"
[ "$WB" = wb ] && EXTRA="$EXTRA -o writeback_cache"
case "$EXTRA" in *--metrics*|*" -d"*) echo "metrics or debug flag in benchmark run"; exit 2 ;; esac
if [ "$FLOW" != local ]; then
  set -a; . "$ENVF"; set +a
  export MOUNTOS_DISCOVERY_URL=${MOUNTOS_DISCOVERY_URL:-https://hub.mountos.io}
fi
mount_it() {
  mkdir -p "$MP" "$1"
  printf '%s\n' "$MOUNTOS_SECRET_ACCESS_KEY" | "$BIN" mount "$MP" -a "$MOUNTOS_ACCESS_KEY_ID" -s $EXTRA --disk-cache-dir "$1" >"$OUT/mount.$2.log" 2>&1
  for _ in $(seq 1 30); do mountpoint -q "$MP" && break; sleep 1; done
  mountpoint -q "$MP" || { echo "MOUNT FAILED"; tail -5 "$OUT/mount.$2.log"; return 1; }
  { pgrep -af "$BIN mount" | sed -E 's/ -a [^ ]+/ -a <key>/'; } >"$OUT/mount.$2.cmdline"
  grep " $MP " /proc/self/mountinfo >"$OUT/mount.$2.mountinfo"
}
umount_it() { fusermount3 -u "$MP" 2>/dev/null || umount "$MP"; sleep 1; }
snap() { { date -u +%FT%TZ; cat /proc/net/dev; cat /proc/diskstats; cat /proc/pressure/cpu 2>/dev/null; cat /proc/pressure/io 2>/dev/null; cat /proc/meminfo | head -8; } >"$OUT/$1"; }
{
echo "LABEL RUN=$RUN FLOW=$FLOW MODE=$MODE WB=$WB"
echo "kernel=$(uname -r) nproc=$(nproc)"
echo "mountos=$("$BIN" --version 2>&1 | head -1) sha256=$(sha256sum "$BIN" | cut -c1-16) flags=[$EXTRA]"
echo "start $(date -u +%FT%TZ)"
sync; echo 3 >/proc/sys/vm/drop_caches
if [ "$FLOW" = local ]; then
  D=$LOCALDIR/c-$RUN; rm -rf "$D"
  snap snap.before
  t0=$(date +%s.%N)
  git clone -q --no-local "file://$SRC" "$D" 2>"$OUT/clone.err"; rc=$?
  t1=$(date +%s.%N)
  sync; src=0
  t2=$(date +%s.%N)
  snap snap.after
else
  mount_it "$CACHE" a || exit 1
  D=$MP/c-$RUN
  snap snap.before
  t0=$(date +%s.%N)
  git clone -q --no-local "file://$SRC" "$D" 2>"$OUT/clone.err"; rc=$?
  t1=$(date +%s.%N)
  "$BIN" sync -m "$MP" >"$OUT/sync.out" 2>&1; src=$?
  t2=$(date +%s.%N)
  snap snap.after
fi
clone=$(awk "BEGIN{printf \"%.2f\", $t1 - $t0}"); durable=$(awk "BEGIN{printf \"%.2f\", $t2 - $t0}"); sync=$(awk "BEGIN{printf \"%.2f\", $t2 - $t1}")
echo "RUN $LABEL $RUN clone=$clone sync=$sync DURABLE=$durable git_rc=$rc sync_rc=$src"
echo "CHECK head=$(git -C "$D" rev-parse HEAD) files=$(git -C "$D" ls-files | wc -l) pack=$(du -sb "$D/.git/objects/pack" | cut -f1)"
if [ "$FLOW" != local ]; then
  umount_it
  mount_it "$CACHE-cold" b || exit 1
  D=$MP/c-$RUN
fi
git -C "$D" fsck --no-dangling >"$OUT/fsck.out" 2>&1 && echo "FSCK=clean" || { echo "FSCK=FAIL"; tail -3 "$OUT/fsck.out"; }
if [ "$FLOW" != local ]; then umount_it; rm -rf "$CACHE" "$CACHE-cold"; else rm -rf "$D"; fi
echo "end $(date -u +%FT%TZ)"
} 2>&1 | tee "$OUT/run.log"
