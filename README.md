# mountOS blog data

This repository keeps the raw data of the measurements that posts on the [mountOS blog](https://mountos.io/blog) report. Each post links to its folder here, so every number in the post can be checked against the logs that produced it.

## Layout

```
<post-slug>/<run-id>/
  <cloud>-client/      client run logs, one folder per run, machine capture, system metrics, counter extracts
  server-logs-<cloud>/ node versions, machine facts, and counter extracts, one folder per node
  setup/               run scripts, node types, volume and storage configuration
  viewer/              git trace files of the median run of each set
scripts/redact.py      the tool that copies a run into this repository
```

The post slug is the last part of the post URL. A rerun on a new release gets a new run folder, and the earlier folders stay as they are. Files are added after publication. A correction may change or remove a file when the redaction missed an identifier. Measurements are never changed.

### Client folder

A client folder holds these files and folders.

| Path | Content |
| --- | --- |
| `out/<run>/` (first benchmark) | One folder per run. The run name holds the repository, cloud, volume kind, mount mode, write cache setting, batch, and run number. |
| `out/<run>/run.log` | The timing line of the run (`clone`, `sync`, and `DURABLE` seconds), the commit and file count checks, the `git fsck` result, and the start and end time. |
| `out/<run>/sync.out` | Output of the `sync` command that ends the run. Local disk runs have none. |
| `out/<run>/mount.a.*`, `mount.b.*` | Command line (`.cmdline`) and mount table entry (`.mountinfo`) of the two mounts of a run. Mount `a` runs the clone. Mount `b` is the second mount on an empty disk cache that the check reads. The `.cmdline` files are empty. |
| `out/<run>/fsck.out`, `clone.err` | Output of `git fsck` and the error output of the clone. Both are empty when the run is clean. |
| `out/<run>/snap.before`, `snap.after` | Network device counters of the client at the start and at the end of a run, with a time stamp. |
| `out/matrix-<cloud>-<repo>.log` | One line per run of a test series. |
| `driver-<cloud>.log` | Log of the script that runs all series on the client. |
| `path-proof-<cloud>/` | One untimed run per volume kind and mount mode. Each has `<label>.summary` (timing line), `.cmdline`, `.mountinfo`, `.sync.out`, `.clone.err`, and `<label>.counters.txt` (counter extract). |
| `metrics-<cloud>/` | System samples at one second intervals during the series. `vmstat.txt`, `sar.txt`, `iostat.txt`, and `psi.txt` hold CPU, memory, network, disk, and pressure values. `pids` lists the sampler process numbers. |
| `capture-<cloud>/`, `clientinfo/` | Machine facts of the client: type, CPU, memory, disks, network, kernel settings, installed versions, and cloud metadata. |
| `binaries-*.sha256`, `uname-*.txt`, `client-ebs.txt` | Checksums of the client binaries, the kernel line, and the client disk type. |

A trace round keeps the client folder under `gcp-client/x/`. It has one folder per run in `x/traceout/`. A mounted run there holds `run.log`, `sync.out`, `mount.mountinfo`, `mount.cmdline`, `clone.err`, `trace.err`, the git trace file `trace2.json`, `calls.csv.gz`, and `counters.txt`. A local disk run holds `run.log`, `clone.err`, and `trace2.json`.

### Node folders

A node folder in `server-logs-<cloud>/` holds `ver.txt` (version), `sha.txt` (binary checksum), `counters.txt` (counter extract), and machine facts. The machine facts are `uname.txt`, `os-release.txt`, `lscpu.txt`, `free.txt`, `df.txt`, `lsblk.txt`, `findmnt.txt`, `sysctl.txt`, `netstat.txt`, `imds.txt`, `gce-meta.txt`, and `itype.txt`, depending on the cloud. `ebs-volumes.txt` lists the disks of the nodes.

### Setup folder

`setup/` holds the shell scripts that ran the series on the clients and the nodes, a script that reads the run lines into a table of results, and text files with the node types, database type, disks, buckets, hub storages and volumes, and the result table of the run. The scripts read values that are not published. See Private inputs.

### calls.csv.gz

The file is a gzip text file with one row per file system call and one row per local staging step of the clone. The header is `start_us,duration_us,event,name,bytes`.

| Column | Meaning |
| --- | --- |
| `start_us` | Start of the row in microseconds. The origin is the start of the top git clone process in the git trace file of the same run. A few rows have a negative value because they started before that process. |
| `duration_us` | Duration of the row in microseconds |
| `event` | `call` for a file system call, `local` for a local staging step |
| `name` | Name of the file system call. The value is empty for `local` rows. |
| `bytes` | Size of the data of the row in bytes |

### Counter extracts

A `counters.txt` file has one counter per line in the form `<tag> <name> [<handle>] <value>`. Client files use the tag `before` or `after`, for the start and the end of the run. Node files use `start` or `end`. A node file can have only `end` when no start dump held the counters. Some client files have only `before`. Storage handles appear as `handle-<n>`.

| Name | Meaning |
| --- | --- |
| `bytes_written_to_storage_nodes` | File data that the client wrote to storage nodes |
| `bytes_written_to_object_storage` | File data that the client wrote to the object bucket |
| `bytes_read_from_storage_nodes` | File data that the client read from storage nodes |
| `bytes_read_from_object_storage`, `bytes_range_read_from_object_storage` | File data that the client read from the object bucket, whole and by range |
| `commits_on_two_nodes` | Commits that the node stored on itself and on its pair (node file, per handle) |
| `commits_on_one_node` | Commits that the node stored on one node only (node file, per handle) |
| `node_bytes_written_to_object_storage` | Data that the node wrote to the object bucket |

Together they show where the data of a block volume went. Counters of other series are not published.

### Private inputs

The scripts in `setup/` do not run as published. They read inputs that stay private.

| Input | Content |
| --- | --- |
| `ENVF` and the `/root/*.env` files | Volume settings and access credentials of the test volumes |
| `COUNTER_FILE` | The counter text that a mount returns on request. Full dumps are not published. Extracts are. |
| `TRACE_FILE` | The binary call trace of a mount. It is not published. `calls.csv.gz` is made from it. |
| Block stats path on the nodes | Counter samples of a node. They are not published. The node extracts are made from them. |
| Extract and table generators | Private tools that make `counters.txt` and `calls.csv.gz` from the inputs above |
| Rules file and label map | The private term list of `scripts/redact.py` and its value to label map |

## Redacted information

The data is a copy of the original run folder with host identifiers replaced. `scripts/redact.py` makes the copy. It gives the same value the same label in every file of a run, so references between files stay correct.

| Original value | Replaced with |
| --- | --- |
| Cloud instance IDs, also in folder names | A role label: `aws-client`, `control-node`, `metadata-node`, `storage-node-<zone>-<n>`, or `instance-<n>` |
| Disk (EBS volume) IDs | `disk-<n>` |
| IPv4 and IPv6 addresses, except loopback, unspecified, multicast, and link-local service addresses | `<role>.ip` or `ip-<n>`, `ip6-<n>` |
| EC2 host names (`ip-a-b-c-d`) | `<label>.host` |
| MAC addresses | `mac-<n>` |
| AWS account IDs in ARNs and bucket names | `000000000000` |
| Operator home paths (`/Users/<name>`) | `/home/user` |
| Operator helper scripts that copy files to the hosts or wait on them, and node startup scripts | Left out |
| Azure storage account host names | `azure-account` |
| GCP project IDs, also in internal host names | `gcp-project` |
| GCP project numbers | `000000000000` |
| GCP project prefix in bucket names | `project` |
| GCE instance IDs | `instance-<n>` |
| Database host names | `rds-host` |
| Access key IDs in request URLs | `access-key-<n>` |
| Token part of a metrics path | `token` |
| Disk UUIDs and boot IDs | `disk-uuid-<n>`, `boot-<n>` |
| Account name in client greetings | `User` |
| Storage handles in counters | `handle-<n>` |
| Service, host, bucket, and resource names that identify the deployment | Generic role or resource names, for example `control-node` |
| Internal diagnostics (node logs, full counter dumps, trace dumps, mount logs, archives) | Left out. Counter extracts replace them |
| Hub storages that the run did not use | Row removed |

All other content is unchanged: timings, counters, versions, commands, kernel and machine details, and log text. The run scripts read credentials from environment variables and contain no secret values.

## Copy a run

```bash
python3 scripts/redact.py ~/.mountOS/workspace/tests/<run-id> <post-slug>/<run-id> --keep-storages <ids> --rules <rules-file> --curated [--exclude <path>]
```

`--keep-storages` lists the hub storage IDs that the run used. `--rules` names the private rules file. The file lists the terms to replace and the files to leave out. It stays outside this repository, next to the label map. `--curated` leaves out the raw dumps that the rules file lists. The counter extracts and the `calls.csv.gz` files are made from the original run folder before the copy. `--exclude` leaves out one source file, relative to the run folder. The tool stops if a destination file already exists with different content. A repeat copy of the same run gives the same bytes, so new data (for example, a second cloud) can be added to a published run folder. The tool keeps its value-to-label map next to the original data, outside this repository.

## License

The data and documentation are licensed under [CC BY 4.0](LICENSE). Credit "mountOS" and link to the post or this repository. The scripts in `scripts/` are licensed under the [MIT License](scripts/LICENSE).
