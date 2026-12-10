#!/bin/bash
# Usage (root on a client): sample-start.sh OUTDIR  -- starts 1 s samplers, writes a pid file.
O=${1:?outdir}; mkdir -p "$O"
nohup vmstat -t 1 >"$O/vmstat.txt" 2>&1 &
echo $! >"$O/pids"
nohup sar -n DEV,TCP,ETCP -u -r -P ALL 1 >"$O/sar.txt" 2>&1 &
echo $! >>"$O/pids"
nohup iostat -dxt 1 >"$O/iostat.txt" 2>&1 &
echo $! >>"$O/pids"
nohup bash -c 'while true; do date -u +%FT%TZ; cat /proc/pressure/cpu /proc/pressure/io /proc/pressure/memory 2>/dev/null; sleep 1; done' >"$O/psi.txt" 2>&1 &
echo $! >>"$O/pids"
echo "samplers started in $O"
