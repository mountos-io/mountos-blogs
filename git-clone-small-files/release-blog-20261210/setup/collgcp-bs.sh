#!/bin/bash
N=$(hostname -s); D=/var/tmp/collect-$N; rm -rf $D; mkdir -p $D
journalctl -u storage-node --no-pager -o short-iso > $D/storage-node.journal 2>&1
journalctl -b --no-pager -p warning -o short-iso > $D/boot-warnings.journal 2>&1
uname -a > $D/uname.txt; cat /etc/os-release > $D/os-release.txt
storage-node --version > $D/ver.txt 2>&1; sha256sum /usr/local/bin/storage-node > $D/sha.txt
M="http://metadata.google.internal/computeMetadata/v1/instance"
{ for k in machine-type zone name cpu-platform; do echo "$k: $(curl -fsS -H Metadata-Flavor:Google $M/$k)"; done; } > $D/gce-meta.txt
lscpu > $D/lscpu.txt; free -m > $D/free.txt
lsblk -o NAME,SIZE,TYPE,MOUNTPOINT,MODEL > $D/lsblk.txt; df -h > $D/df.txt; findmnt > $D/findmnt.txt
sysctl net.ipv4.tcp_congestion_control net.core.default_qdisc > $D/sysctl.txt 2>&1
grep -E '^(Tcp|Ip)Ext' /proc/net/netstat > $D/netstat.txt 2>&1
tar czf /var/tmp/collect-$N.tgz -C /var/tmp collect-$N
sha256sum /var/tmp/collect-$N.tgz; ls -l /var/tmp/collect-$N.tgz
