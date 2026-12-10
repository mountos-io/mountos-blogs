#!/bin/bash
O=${1:?outdir}; while read -r p; do kill "$p" 2>/dev/null; done <"$O/pids"; sleep 1; ls -l "$O"
