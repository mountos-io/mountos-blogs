#!/bin/bash
D=/var/tmp/clientinfo; rm -rf $D; mkdir -p $D
uname -a > $D/uname-gcp.txt; cat /etc/os-release > $D/os-release.txt
lscpu > $D/lscpu.txt; free -m > $D/free.txt; lsblk -o NAME,SIZE,TYPE,MOUNTPOINT,MODEL > $D/lsblk.txt; df -h > $D/df.txt
M="http://metadata.google.internal/computeMetadata/v1/instance"
{ for k in machine-type zone name cpu-platform; do echo "$k: $(curl -fsS -H Metadata-Flavor:Google $M/$k)"; done; } > $D/gce-meta.txt
sysctl net.ipv4.tcp_congestion_control net.core.default_qdisc > $D/sysctl.txt 2>&1
ls /var/tmp | head -50 > $D/vartmp-ls.txt
cd /var/tmp; tar czf /var/tmp/gcp-client.tgz out capture-gcp metrics-gcp path-proof-gcp driver-gcp.log clientinfo $(ls binaries-gcp* 2>/dev/null)
sha256sum /var/tmp/gcp-client.tgz; ls -l /var/tmp/gcp-client.tgz; cat $D/vartmp-ls.txt
