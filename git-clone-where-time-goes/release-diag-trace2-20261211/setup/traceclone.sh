#!/bin/bash
# Usage (root on the client): traceclone.sh LABEL FLOW RUN   (FLOW = obj | blk | local, ENVF = volume env file for obj and blk)
# One Go clone with the trace client on a fresh exclusive writeback mount, fresh disk cache dir, cold page cache.
# git writes its own trace2 event stream (GIT_TRACE2_EVENT) to trace2.json in the run folder, for the clone only.
# local = same clone onto the local disk (no mount, reference). Trace run, not a benchmark.
LABEL=$1; FLOW=$2; RUN=$3
BIN=/usr/local/bin/mountos
SRC=/var/tmp/src/go.git
MP=/mnt/cl
LOCALDIR=${LOCALDIR:-/var/tmp/localdisk}
OUT=/var/tmp/traceout/$RUN; mkdir -p "$OUT"
CACHE=/var/tmp/mcache-$RUN
EXTRA="--no-io-uring --metrics --exclusive / -o writeback_cache"
if [ "$FLOW" != local ]; then
  set -a; . "$ENVF"; set +a
  export MOUNTOS_DISCOVERY_URL=${MOUNTOS_DISCOVERY_URL:-https://hub.mountos.io}
fi
umount_it() { fusermount3 -u "$MP" 2>/dev/null || umount "$MP"; sleep 1; }
{
echo "LABEL RUN=$RUN FLOW=$FLOW flags=[$EXTRA]"
echo "kernel=$(uname -r) nproc=$(nproc) git=$(git --version)"
echo "mountos=$("$BIN" --version 2>&1 | head -1) sha256=$(sha256sum "$BIN" | cut -c1-16)"
echo "start $(date -u +%FT%TZ)"
sync; echo 3 >/proc/sys/vm/drop_caches
if [ "$FLOW" = local ]; then
  D=$LOCALDIR/c-$RUN; rm -rf "$D"; mkdir -p "$LOCALDIR"
else
  mkdir -p "$MP" "$CACHE"
  printf '%s\n' "$MOUNTOS_SECRET_ACCESS_KEY" | "$BIN" mount "$MP" -a "$MOUNTOS_ACCESS_KEY_ID" -s $EXTRA --disk-cache-dir "$CACHE" >"$OUT/mount.log" 2>&1
  for _ in $(seq 1 30); do mountpoint -q "$MP" && break; sleep 1; done
  mountpoint -q "$MP" || { echo "MOUNT FAILED"; tail -5 "$OUT/mount.log"; exit 1; }
  { pgrep -af "$BIN mount" | sed -E 's/ -a [^ ]+/ -a <key>/'; } >"$OUT/mount.cmdline"
  grep " $MP " /proc/self/mountinfo >"$OUT/mount.mountinfo"
  D=$MP/c-$RUN
  cat "$COUNTER_FILE" >"$OUT/counters.before" 2>&1
fi
t0=$(date +%s.%N)
GIT_TRACE2_EVENT="$OUT/trace2.json" GIT_TRACE2_EVENT_NESTING=10 git clone -q --no-local "file://$SRC" "$D" 2>"$OUT/clone.err"; rc=$?
t1=$(date +%s.%N)
if [ "$FLOW" = local ]; then
  sync; src=0; drc=NA
else
  "$BIN" sync -m "$MP" >"$OUT/sync.out" 2>&1; src=$?
fi
t2=$(date +%s.%N)
if [ "$FLOW" != local ]; then
  cat "$TRACE_FILE" >"$OUT/trace.bin" 2>"$OUT/trace.err"; drc=$?
  cat "$COUNTER_FILE" >"$OUT/counters.after" 2>&1
fi
clone=$(awk "BEGIN{printf \"%.2f\", $t1 - $t0}"); durable=$(awk "BEGIN{printf \"%.2f\", $t2 - $t0}"); sync=$(awk "BEGIN{printf \"%.2f\", $t2 - $t1}")
echo "RUN $LABEL $RUN clone=$clone sync=$sync DURABLE=$durable git_rc=$rc sync_rc=$src trace_rc=$drc trace_bytes=$(stat -c %s "$OUT/trace.bin" 2>/dev/null || echo 0) trace2_bytes=$(stat -c %s "$OUT/trace2.json" 2>/dev/null || echo 0)"
echo "CHECK head=$(git -C "$D" rev-parse HEAD) files=$(git -C "$D" ls-files | wc -l)"
if [ "$FLOW" = local ]; then rm -rf "$D"; else umount_it; rm -rf "$CACHE"; fi
echo "end $(date -u +%FT%TZ)"
} 2>&1 | tee "$OUT/run.log"
