#!/bin/bash
# Usage (root on a client): capture-machine.sh OUTDIR
# Machine, OS, kernel, CPU, memory, NIC, disk, cloud metadata and tool versions of a benchmark client.
O=${1:?outdir}; mkdir -p "$O"
{
  date -u +%FT%TZ; hostname; uname -a; cat /etc/os-release; echo; cat /proc/cmdline
  echo "== lscpu"; lscpu
  echo "== memory"; free -m; grep -E 'MemTotal|HugePages_Total|Hugepagesize' /proc/meminfo
  echo "== numa"; lscpu | grep -i numa
  echo "== thp"; cat /sys/kernel/mm/transparent_hugepage/enabled
  echo "== cpu governor"; cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>&1
} >"$O/machine.txt" 2>&1
{
  echo "== blk"; lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS,MODEL,ROTA,SCHED; echo; df -hT /var/tmp /; findmnt -no SOURCE,FSTYPE,OPTIONS /var/tmp
  for d in /sys/block/nvme*n1; do echo "$d $(cat $d/queue/scheduler 2>&1) nr_requests=$(cat $d/queue/nr_requests) rq_affinity=$(cat $d/queue/rq_affinity)"; done
} >"$O/disk.txt" 2>&1
{
  IF=$(ip -o route show default | awk '{print $5; exit}')
  echo "default iface $IF"; ip -br addr; ip route; echo "== ethtool -i"; ethtool -i $IF; echo "== ethtool"; ethtool $IF
  echo "== channels"; ethtool -l $IF; echo "== ring"; ethtool -g $IF; echo "== coalesce"; ethtool -c $IF; echo "== features"; ethtool -k $IF | head -60
  echo "== sysctl net"; sysctl net.core.rmem_max net.core.wmem_max net.ipv4.tcp_rmem net.ipv4.tcp_wmem net.ipv4.tcp_congestion_control net.core.default_qdisc net.ipv4.tcp_mtu_probing
  echo "== qdisc"; tc qdisc show dev $IF
  echo "== ethtool -S (nonzero)"; ethtool -S $IF | awk -F: '$2+0!=0'
} >"$O/network.txt" 2>&1
{
  echo "== versions"; /usr/local/bin/mountos --version | head -1; sha256sum /usr/local/bin/mountos; git --version; fusermount3 --version 2>&1 | head -1; fio --version; python3 --version
  echo "== fuse"; cat /sys/module/fuse/parameters/* 2>/dev/null | head; ls /sys/module/fuse/parameters 2>/dev/null
  echo "== limits"; ulimit -a
  echo "== pkgs"; (rpm -q kernel git fuse3 2>/dev/null || dpkg -l linux-image-\* git fuse3 2>/dev/null | awk '/^ii/{print $2,$3}')
} >"$O/versions.txt" 2>&1
# Cloud metadata (no credentials).
{
  T=$(curl -s -m 3 -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 60')
  if [ -n "$T" ]; then
    for k in instance-id instance-type ami-id placement/availability-zone placement/region local-ipv4 network/interfaces/macs/; do echo "aws $k: $(curl -s -m 3 -H "X-aws-ec2-metadata-token: $T" http://169.254.169.254/latest/meta-data/$k | tr '\n' ' ')"; done
  else
    for k in instance/machine-type instance/zone instance/cpu-platform instance/image instance/id instance/network-interfaces/0/ip instance/disks/; do echo "gcp $k: $(curl -s -m 3 -H 'Metadata-Flavor: Google' http://metadata.google.internal/computeMetadata/v1/$k?recursive=false | tr '\n' ' ')"; done
  fi
} >"$O/cloud-metadata.txt" 2>&1
echo "captured $O"; ls -l "$O"
