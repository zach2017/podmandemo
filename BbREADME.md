# Bitbucket Data Center on Kubernetes: finding the cause of intermittent 5xx

Four shell scripts that answer one question: when Bitbucket returns a 500, was it
the request itself, the file system, the database, or the pod and node it runs on?

| Script | Use it to | Changes anything? |
|---|---|---|
| `bb-monitor.sh` | Sample node, pod, JVM, storage and database every 30 s; alert when a threshold breaks or 5xx appear | Writes and deletes a 4 KB file `.bbmon-probe.*` in the local and shared home to time the storage (`-W` turns it off) |
| `bb-500-analyze.sh` | Read the access and application logs of every pod and explain the 5xx: when, which pod, which action, which user, which exception | No |
| `bb-capture.sh` | Take thread dumps, JVM/GC state, cgroup, NFS and network details from one pod while the problem is live | No |
| `bb-db-check.sh` | Look at connections, locks and long statements on the database side (PostgreSQL only) | No |

Defaults match the Atlassian Helm chart: namespace `bitbucket`, pod label
`app.kubernetes.io/name=bitbucket`, container `bitbucket`. Change them with
`-n`, `-l`, `-c`. Every script prints its options with `-h`.

## Quick start

```
chmod +x bb-*.sh

# 1. leave this running in tmux/screen; Ctrl-C stops it
./bb-monitor.sh -n bitbucket

# 2. after users have seen 500s: what failed, and why
./bb-500-analyze.sh -n bitbucket
./bb-500-analyze.sh -n bitbucket -s '2026-12-09 05:00' -e '2026-12-09 06:00'   # one window
./bb-500-analyze.sh -n bitbucket -I ingress-nginx                              # plus the ingress view

# 3. while it is happening (the monitor does this by itself on a burst or restart)
./bb-capture.sh -n bitbucket -p bitbucket-0

# 4. database side, as the database user Bitbucket uses
PGPASSWORD=... ./bb-db-check.sh "host=db.example.com dbname=bitbucket user=bitbucket"
PGPASSWORD=... ./bb-db-check.sh -w 10 "host=..."      # one line every 10 s
```

Working order for an intermittent problem:

1. Run `bb-500-analyze.sh` first. It tells you whether Bitbucket itself produced
   the 5xx, and whether they cluster on a time, a pod, an endpoint or a user.
2. Take the worst minutes from its section 2 and look at the same minutes in the
   monitor's `alerts.log` and `pods.csv`.
3. Open the thread dumps of the matching capture and look at what the
   `http-nio-*` threads are waiting for (database connection, file read, lock, git).

## Is the 5xx from Bitbucket at all?

- In `atlassian-bitbucket-access.log` with a 5xx status: Bitbucket answered it.
  Section 5 of the report shows the exception.
- Not in Bitbucket's access log, but users saw it: something in front made it.
  With ingress-nginx, 502 means the connection to the pod failed (restart, kill),
  503 means no Ready pod, 504 means the pod was slower than the proxy timeout.
- Only one pod produces them: look at that pod and its node, not at shared services.

## Which cause leaves which trace

### Bitbucket activity

| Cause | What the scripts show | What to do |
|---|---|---|
| CI clone and fetch storms | `GIT` column and CPU high, `THR%` high, 5xx on `/scm/...`, some running about 5 minutes, "ticket could not be acquired" in the log | Poll less or use webhooks, shallow clones, the SCM cache; add CPU or nodes. Raising ticket limits or heap first usually makes it worse |
| One endpoint or app (plugin) is broken | One endpoint with a fail rate near 100%, fails in milliseconds, exception from a non-Atlassian package | Update or disable the app; it is a bug or bad data, not infrastructure |
| One integration user hammering the API | One user holds most 5xx and far more than its share of traffic | Fix the script: paging, fewer parallel calls, rate limiting |
| Very large push, merge or pull request | 5xx on `git-receive-pack` or `.../merge`, memory spikes, "OOM-killed process" alert while the pod stays up | More memory headroom above the heap, hook and merge-check review |
| Something scheduled | Report says "Periodic": same minutes every hour or day | Backups, mirror or directory sync, nightly builds, CronJobs, database maintenance |
| Cluster member dropping out | Hazelcast signatures, restarts, not-Ready alerts | Pod restarts, network between pods, node drains |

### File system

| Cause | What the scripts show | What to do |
|---|---|---|
| Shared home (NFS) slow or stalled | `FSs` column in the hundreds of ms, `-1`, or "does not answer"; "Stale file handle", "Input/output error"; per-operation times in the capture's `nfs-mountstats.txt` | NFS server load, network, mount options. Atlassian supports NFSv3 for the shared home; NFSv4 and Amazon EFS only once every repository is on Bitbucket Mesh, and EFS is not advised with Git LFS |
| Disk or inodes full | Disk alerts, "No space left on device", write probe fails | Clean `tmp`, `log`, caches; grow the volume |
| Cloud volume out of IOPS or burst credits | `FSh` spikes in waves, io pressure alert | Volume type and size, IOPS metrics of the disk |
| Too many open files | "Too many open files", open-files alert | Raise the `nofile` limit of the container runtime |
| Left-over lock files | "index.lock" or ".lock: File exists" | Find the crashed git process that left it; check for OOM kills |

### Database

| Cause | What the scripts show | What to do |
|---|---|---|
| Connection pool exhausted | 5xx that ran about 15 s on many unrelated URLs, "database pool is exhausted", `bb-db-check.sh` shows one client at 80 connections and long or blocked statements | Find what holds the connections (section 3 and 4 of the check). Only then raise `db.pool.size.max`, and `max_connections` to more than nodes x pool size |
| Database restart or failover | Burst on all pods in the same minute, connection errors, check shows a recent start time | Failover and maintenance windows, proxy or pooler in between |
| Locks and slow statements | Blocked sessions, sessions idle in transaction, deadlock counter rising | The statement and the app behind it; vacuum and statistics |
| Server connection limit | "too many clients" or "remaining connection slots" | `max_connections` against all clients of the server |
| Network or DNS to the database | `DB` column spikes or `-1`, DNS alert, `UnknownHostException`, "connect timed out" | CoreDNS, network policies, connection tracking on the node |

### Pod, JVM and node

| Cause | What the scripts show | What to do |
|---|---|---|
| CPU limit too low | `THR%` above 25: the kernel held the container back | Raise or remove the CPU limit; requests near real use |
| Memory limit too close to the heap | `MEM%` above 90, OOM-kill alert, restarts with `OOMKilled` | Git runs outside the JVM: keep the container limit well above `-Xmx` |
| JVM heap pressure | `OLD%` above 85, full GCs, `GC%` high, `OutOfMemoryError` | Heap dump analysis, apps that leak, then a larger heap |
| Readiness flapping, restarts | "not Ready" and restart alerts, `Unhealthy` events | Whatever made the pod slow at that time (rows just before) |
| Node under pressure, noisy neighbours | Node alerts; `node-pods.txt` in the capture lists who else is there | Dedicated nodes or anti-affinity, node size |

## Settings

Thresholds are environment variables of `bb-monitor.sh`, for example
`TH_FS_MS=50 TH_THROTTLE_PCT=10 ./bb-monitor.sh`. The full list is at the top of
the script. `KUBECTL="kubectl --context prod"` or `KUBECTL=oc` works for all scripts.

For pool and ticket gauges, switch on the Helm chart's JMX exporter
(`monitoring.exposeJmxMetrics=true`); `bb-capture.sh` then saves the Hikari pool,
ticket and thread-pool metrics it finds on port 9999 (`JMX_PORT`).

## What you need

- `kubectl` with get and exec on the namespace. Events, `kubectl top` and node
  access are optional; the scripts say what they could not read.
- bash and awk on your machine (written to avoid bash 4 features so the macOS
  default should work; tested with bash 5.2 and mawk on Linux). `psql` for the
  database check.
- In the pod: bash and coreutils. JDK tools (`jstat`, `jcmd`) are used when present,
  as they are in the Atlassian image.

## Limits

- Tested against a simulated cluster: a stand-in `kubectl`, real JVMs and a real
  PostgreSQL 16, synthetic Bitbucket logs. Not yet run against a live Bitbucket
  cluster, so try `./bb-monitor.sh -1` first and check the numbers look sane.
- The "what this points to" lines are leads, not verdicts.
- Log times are in the pod's time zone (normally UTC); your terminal may differ.
- Reports and captures contain user names, IP addresses and URLs. Password-like
  values are masked, but read a bundle before you send it to anyone.
- Each monitor sample starts two short `jstat` runs in the pod (about half a
  CPU-second in the test); `-J` skips them, and they are skipped automatically
  when the container is within 3% of its memory limit.
- A thread dump pauses the JVM for milliseconds. No heap dumps are taken.
- If the shared home hangs while the probe writes, a `.bbmon-probe.*` file can
  be left behind; it is safe to delete.
