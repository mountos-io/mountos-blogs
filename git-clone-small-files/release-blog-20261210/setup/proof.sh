#!/bin/bash
# Usage (root on a client): proof.sh LABEL FLOW MODE WB OUTDIR   (ENVF set for obj and blk, REPO=go|k8s)
# One UNTIMED clone with --metrics. Saves the counters before and after, the mount command line and mountinfo.
# Timed benchmark runs never carry --metrics. This run proves the flags and, for blk, the data path.
LABEL=$1; FLOW=$2; MODE=$3; WB=$4; OUT=$5; mkdir -p "$OUT"
BIN=/usr/local/bin/mountos; MP=/mnt/cl; CACHE=/var/tmp/mcache-proof-$LABEL; REPO=${REPO:-go}
EXTRA="--no-io-uring --metrics"
[ "$MODE" = excl ] && EXTRA="$EXTRA --exclusive /"
[ "$WB" = wb ] && EXTRA="$EXTRA -o writeback_cache"
set -a; . "$ENVF"; set +a
export MOUNTOS_DISCOVERY_URL=${MOUNTOS_DISCOVERY_URL:-https://hub.mountos.io}
mkdir -p "$MP" "$CACHE"; sync; echo 3 >/proc/sys/vm/drop_caches
printf '%s\n' "$MOUNTOS_SECRET_ACCESS_KEY" | "$BIN" mount "$MP" -a "$MOUNTOS_ACCESS_KEY_ID" -s $EXTRA --disk-cache-dir "$CACHE" >"$OUT/$LABEL.mount.log" 2>&1
for _ in $(seq 1 30); do mountpoint -q "$MP" && break; sleep 1; done
mountpoint -q "$MP" || { echo "MOUNT FAILED"; tail -5 "$OUT/$LABEL.mount.log"; exit 1; }
{ pgrep -af "$BIN mount" | sed -E 's/ -a [^ ]+/ -a <key>/'; } >"$OUT/$LABEL.cmdline"
grep " $MP " /proc/self/mountinfo >"$OUT/$LABEL.mountinfo"
cat "$COUNTER_FILE" >"$OUT/$LABEL.counters.before" 2>&1
t0=$(date +%s.%N)
git clone -q --no-local "file:///var/tmp/src/$REPO.git" "$MP/p-$LABEL" 2>"$OUT/$LABEL.clone.err"; rc=$?
"$BIN" sync -m "$MP" >"$OUT/$LABEL.sync.out" 2>&1
t1=$(date +%s.%N)
cat "$COUNTER_FILE" >"$OUT/$LABEL.counters.after" 2>&1
echo "PROOF $LABEL rc=$rc elapsed=$(awk "BEGIN{printf \"%.2f\", $t1-$t0}") flags=[$EXTRA]" | tee "$OUT/$LABEL.summary"
fusermount3 -u "$MP" 2>/dev/null || umount "$MP"; sleep 1; rm -rf "$CACHE"
