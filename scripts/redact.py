#!/usr/bin/env python3
"""Copy one benchmark run folder into <slug>/<run-id>/ with host identifiers replaced by stable labels.

Usage: redact.py SRC_RUN_DIR DEST_RUN_DIR --keep-storages 3,4,8,12 --rules RULES.json [--curated] [--exclude setup/helper.sh]

Replaced: cloud instance and disk IDs, IPv4 and IPv6 addresses, MAC addresses, host names, account IDs, operator home
paths, storage account hosts, project ids and numbers, instance ids, database host names, access key ids, disk UUIDs,
boot ids, and hub storage rows that the run did not use. The rules file lists further private terms to replace or drop.
It stays outside this repository, next to the label map. --exclude leaves out files that only operate the hosts and
play no part in the measurement. The same value always gets the same label in one run, so cross-file references stay
intact. Gzip files and tar archives are rewritten member by member. A destination file that exists with different
content stops the copy, so published data is never overwritten.
"""
import argparse
import fnmatch
import gzip
import io
import ipaddress
import json
import re
import sys
import tarfile
from pathlib import Path

INSTANCE = re.compile(r'\bi-0[0-9a-f]{7,16}\b')
EBS = re.compile(r'\bvol-?0[0-9a-f]{16}\b')
EC2_HOST = re.compile(r'\bip-(\d{1,3})-(\d{1,3})-(\d{1,3})-(\d{1,3})\b')
IPV4 = re.compile(r'(?<![\d.])(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(?![\d])(?!\.\d)')
IPV6 = re.compile(r'(?<![0-9A-Za-z:])(?:[0-9a-fA-F]{1,4}:){1,7}:(?:[0-9a-fA-F]{1,4}(?::[0-9a-fA-F]{1,4}){0,6})?(?![0-9A-Za-z:])')
MAC = re.compile(r'\b[0-9a-f]{2}(?::[0-9a-f]{2}){5}\b')
ARN_ACCOUNT = re.compile(r'(arn:aws[a-z-]*:[a-z0-9-]*:[a-z0-9-]*:)\d{12}')
BUCKET_ACCOUNT = re.compile(r'(?<=-)\d{12}(?![\d])')
HOME = re.compile(r'/Users/[^/\s\'"]+')
AZURE_HOST = re.compile(r'\b[a-z0-9]{3,24}(?=\.blob\.core\.windows\.net)')
GCP_PROJECT = re.compile(r'\bproject-([0-9a-f]{8})-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{3,12}\b')
GCP_PROJECT_NUMBER = re.compile(r'(?<=projects/)\d{6,}\b')
GCE_INSTANCE = re.compile(r'(?<=instanceId=)\d{15,20}\b')
RDS_HOST = re.compile(r'\b[a-z0-9-]+\.[a-z0-9]{12}\.[a-z0-9-]+\.rds\.amazonaws\.com\b')
ACCESS_KEY = re.compile(r'(?<=accessKeyId=)[A-Za-z0-9]{16,40}\b')
DISK_UUID = re.compile(r'(?<=UUID=)"?[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}"?')
BOOT_ID = re.compile(r'(?<=systemd-private-)[0-9a-f]{32}\b')
STORAGE_ROW = re.compile(r'^(\d+) \S+ (?:object|block) \S+ https?://\S+$')
MAP_NAME = '.redact-labels.json'


class Labels:
  """Value to label map. It is saved next to the private source data, never in the public copy, so a later copy of
  the same run (for example, after a second cloud's data arrives) gives every known value the same label."""

  def __init__(self, path: Path) -> None:
    self.path = path
    self.ids: dict[str, str] = json.loads(path.read_text()) if path.exists() else {}
    self.project_hash: re.Pattern[str] | None = None  # GCP project id prefix, reused in bucket names

  def get(self, value: str, kind: str) -> str:
    if value not in self.ids:
      n = 1 + sum(1 for v in self.ids.values() if v.startswith(f'{kind}-') and v[len(kind) + 1:].isdigit())
      self.ids[value] = f'{kind}-{n}'
    return self.ids[value]

  def save(self) -> None:
    self.path.write_text(json.dumps(self.ids, indent=1, sort_keys=True))


def keep_ip(text: str) -> bool:
  try:
    ip = ipaddress.ip_address(text)
  except ValueError:
    return True  # not an address, for example a version string
  return ip.is_loopback or ip.is_unspecified or ip.is_multicast or text.startswith('255.') or text == '169.254.169.254'


class Rules:
  """Private term list: ordered substitutions, line drops, and file drops. It names the internal terms that the public
  script must not name."""

  def __init__(self, path: Path) -> None:
    d = json.loads(path.read_text())
    self.service = d.get('service_names', {})
    self.service_re = re.compile(r'(?<![A-Za-z0-9])(' + '|'.join(map(re.escape, self.service)) + r')(?![A-Za-z0-9])', re.I) if self.service else None
    self.node_repeat = re.compile(r'\b(' + '|'.join(sorted(set(self.service.values()))) + r')(?:-\1)+\b') if self.service else None
    self.drop_first = [re.compile(x) for x in d.get('drop_lines_first', [])]
    self.pre = [(re.compile(a), b) for a, b in d.get('pre', [])]
    self.path = [(re.compile(a), b) for a, b in d.get('path', [])]
    self.labeled = [(re.compile(a), b, mode) for a, b, mode in d.get('labeled', [])]
    self.post = [(re.compile(a), b) for a, b in d.get('post', [])]
    self.drop_last = [re.compile(x) for x in d.get('drop_lines_last', [])]
    self.curated_drop = d.get('curated_drop', [])
    self.drop_files = d.get('drop_files', [])

  def rename(self, text: str) -> str:
    return self.service_re.sub(lambda m: self.service[m[0].lower()], text) if self.service_re else text


def known_labels(src: Path, labels: Labels, rules: Rules) -> None:
  """Names hosts by role and zone from the run's own capture files, before the generic counters start."""
  hosts = []
  for ver in sorted(src.glob('server-logs-*/i-*/ver.txt')):
    words = ver.read_text().split()
    imds = dict(l.split('=', 1) for l in (ver.parent / 'imds.txt').read_text().splitlines() if '=' in l) if (ver.parent / 'imds.txt').exists() else {}
    hosts.append((rules.service.get(words[0].lower(), 'node') if words else 'node', imds.get('placement/availability-zone', ''), ver.parent.name, imds.get('local-ipv4')))
  seen: dict[str, int] = {}
  for r, zone, iid, ip in sorted(hosts):
    key = f'{r}-{zone[-2:]}' if r == 'storage-node' and zone else r
    seen[key] = seen.get(key, 0) + 1
    name = f'{key}-{seen[key]}' if r == 'storage-node' else key
    labels.ids.setdefault(iid, name)
    if ip:
      labels.ids.setdefault(ip, f'{name}.ip')
  hashes = set()
  for f in src.rglob('*'):
    if f.is_file() and not f.name.endswith(('.gz', '.tgz')):
      hashes.update(GCP_PROJECT.findall(f.read_text('latin-1')))
  if hashes:
    # Bucket names carry the full 8-character prefix or its first 4 characters after a hyphen.
    alts = sorted(hashes) + [f'(?<=-){h[:4]}' for h in sorted(hashes)]
    labels.project_hash = re.compile(r'\b(?:' + '|'.join(alts) + r')\b')
  for meta in src.glob('*/capture-*/cloud-metadata.txt'):
    client = meta.parent.parent.name  # for example aws-client
    for line in meta.read_text().splitlines():
      if 'instance-id:' in line:
        labels.ids.setdefault(line.split()[-1], client)
      if 'local-ipv4:' in line:
        labels.ids.setdefault(line.split()[-1], f'{client}.ip')


def redact(text: str, labels: Labels, keep_storages: set[str], rules: Rules) -> str:
  text = '\n'.join(l for l in text.split('\n') if not any(p.search(l) for p in rules.drop_first))
  text = rules.rename(text)
  for pat, sub in rules.pre:
    text = pat.sub(sub, text)
  text = EC2_HOST.sub(lambda m: labels.get('.'.join(m.groups()), 'ip') + '.host' if not keep_ip('.'.join(m.groups())) else m[0], text)
  text = INSTANCE.sub(lambda m: labels.get(m[0], 'instance'), text)
  text = EBS.sub(lambda m: labels.get(m[0], 'disk'), text)
  text = MAC.sub(lambda m: labels.get(m[0], 'mac'), text)
  text = IPV6.sub(lambda m: m[0] if m[0] in ('::', '::1') else labels.get(m[0].lower(), 'ip6'), text)
  text = IPV4.sub(lambda m: m[0] if keep_ip(m[0]) else labels.get(m[0], 'ip'), text)
  text = ARN_ACCOUNT.sub(r'\g<1>000000000000', text)
  text = BUCKET_ACCOUNT.sub('000000000000', text)
  text = HOME.sub('/home/user', text)
  text = AZURE_HOST.sub('azure-account', text)
  text = GCP_PROJECT.sub('gcp-project', text)
  text = GCP_PROJECT_NUMBER.sub('000000000000', text)
  text = GCE_INSTANCE.sub(lambda m: labels.get(m[0], 'instance'), text)
  if labels.project_hash:
    text = labels.project_hash.sub('project', text)
  text = RDS_HOST.sub('rds-host', text)
  text = ACCESS_KEY.sub(lambda m: labels.get(m[0], 'access-key'), text)
  text = DISK_UUID.sub(lambda m: labels.get(m[0].strip('"'), 'disk-uuid'), text)
  text = BOOT_ID.sub(lambda m: labels.get(m[0], 'boot'), text)
  for pat, arg, mode in rules.labeled:
    text = pat.sub((lambda m, a=arg: labels.get(m[0], a)) if mode == 'label' else arg, text)
  for pat, sub in rules.post:
    text = pat.sub(sub, text)
  lines = [l for l in text.split('\n') if not ((m := STORAGE_ROW.match(l)) and m[1] not in keep_storages) and not any(p.search(l) for p in rules.drop_last)]
  return '\n'.join(lines)


def redact_bytes(data: bytes, name: str, labels: Labels, keep: set[str], rules: Rules) -> bytes:
  if name.endswith(('.tgz', '.tar.gz')):
    out = io.BytesIO()
    # Plain tar, then gzip with a zero mtime, so a repeat copy gives the same bytes.
    with tarfile.open(fileobj=io.BytesIO(data), mode='r:gz') as tin, tarfile.open(fileobj=out, mode='w') as tout:
      for m in tin.getmembers():
        body = tin.extractfile(m).read() if m.isfile() else None
        m.name = redact_path(m.name, labels, rules)
        if body is not None:
          body = redact_bytes(body, m.name, labels, keep, rules)
          m.size = len(body)
        tout.addfile(m, io.BytesIO(body) if body is not None else None)
    return gzip.compress(out.getvalue(), mtime=0)
  if name.endswith('.gz'):
    return gzip.compress(redact_bytes(gzip.decompress(data), name[:-3], labels, keep, rules), mtime=0)
  return redact(data.decode('latin-1'), labels, keep, rules).encode('latin-1')


def redact_path(rel: str, labels: Labels, rules: Rules) -> str:
  rel = rules.rename(INSTANCE.sub(lambda m: labels.get(m[0], 'instance'), rel))
  for pat, sub in rules.path:
    rel = pat.sub(sub, rel)
  return rules.node_repeat.sub(r'\1', rel) if rules.node_repeat else rel


def main() -> int:
  ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
  ap.add_argument('src', type=Path)
  ap.add_argument('dest', type=Path)
  ap.add_argument('--keep-storages', required=True, help='comma-separated hub storage ids the run used')
  ap.add_argument('--rules', required=True, type=Path, help='private rules file, kept outside this repository')
  ap.add_argument('--curated', action='store_true', help='leave out the files that the rules file lists as raw dumps')
  ap.add_argument('--exclude', action='append', default=[], help='source-relative path to leave out, such as an operator helper script')
  a = ap.parse_args()
  keep = set(a.keep_storages.split(','))
  rules = Rules(a.rules)
  labels = Labels(a.src / MAP_NAME)
  known_labels(a.src, labels, rules)
  drops = rules.drop_files + (rules.curated_drop if a.curated else [])
  written = same = 0
  for f in sorted(p for p in a.src.rglob('*') if p.is_file() and p.name not in ('.DS_Store', MAP_NAME)):
    rel = f.relative_to(a.src).as_posix()
    if rel in a.exclude or any(fnmatch.fnmatch(rel, g) for g in drops):
      continue
    out = a.dest / redact_path(rel, labels, rules)
    body = redact_bytes(f.read_bytes(), f.name, labels, keep, rules)
    if out.exists():
      if out.read_bytes() == body:
        same += 1
        continue
      print(f'redact: {out} exists with different content, refusing to overwrite published data', file=sys.stderr)
      return 1
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(body)
    written += 1
  labels.save()
  print(f'redact: {a.src} -> {a.dest}: {written} written, {same} unchanged, {len(labels.ids)} identifiers replaced')
  return 0


if __name__ == '__main__':
  sys.exit(main())
