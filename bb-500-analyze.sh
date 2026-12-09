#!/usr/bin/env bash
# bb-500-analyze.sh - explain the HTTP 5xx responses of Bitbucket Data Center.
# Reads atlassian-bitbucket-access.log and atlassian-bitbucket.log from every
# pod and reports when the errors happen, on which pod, for which Bitbucket
# action, user and client, how long they took, which exception sits behind them
# and which error signatures (database, file system, memory, ...) are in the log.
#
# Usage:
#   ./bb-500-analyze.sh [-n namespace] [-l selector] [-c container] [-H hours] [-L lines]
#                       [-a] [-s 'YYYY-MM-DD HH:MM'] [-e 'YYYY-MM-DD HH:MM'] [-o dir]
#                       [-x /context-path] [-I ingress-namespace [-S selector] [-U text]]
#   ./bb-500-analyze.sh -d directory-with-logs [-s ...] [-e ...] [-o dir]
#
#   -n  namespace                       (default: bitbucket)
#   -l  pod label selector              (default: app.kubernetes.io/name=bitbucket)
#   -c  container name                  (default: bitbucket)
#   -H  read the log files written in the last N hours, rotated ones included (default: 24)
#   -L  keep at most the newest N lines of each log per pod (default: 500000)
#   -a  read every log file in the log directory, whatever its age (can be large)
#   -d  analyse logs already on disk (a support zip, or a previous run's logs/)
#   -s  only look at requests at or after this time   (log time zone, usually UTC)
#   -e  only look at requests at or before this time
#   -o  output directory                (default: ./bb-500-report-<timestamp>)
#   -x  context path if Bitbucket is not served from / (auto-detected otherwise)
#   -I  also summarise 5xx in the ingress-nginx controller log of this namespace
#   -S  ingress controller pod selector (default: app.kubernetes.io/name=ingress-nginx)
#   -U  only count ingress lines containing this text (default: "[<namespace>-")
#
# Output: report.txt (also printed), 5xx-requests.tsv, logs/<pod>/{access,app}.log
# Read-only. The copied logs contain user names and IP addresses.

set -u

NAMESPACE=${NAMESPACE:-bitbucket}
SELECTOR=${SELECTOR:-app.kubernetes.io/name=bitbucket}
CONTAINER=${CONTAINER:-bitbucket}
KUBECTL=${KUBECTL:-kubectl}
EXEC_TIMEOUT=${EXEC_TIMEOUT:-600}
LINES_N=500000
HOURS=24
ALL=0
SRC=""
SINCE=""
UNTIL=""
OUT=""
CTX=""
CTX_SET=0
ING_NS=""
ING_SEL="app.kubernetes.io/name=ingress-nginx"
ING_FILTER=""

usage() { sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//'; }

while getopts "n:l:c:H:L:ad:s:e:o:x:I:S:U:h" opt; do
  case "$opt" in
    n) NAMESPACE=$OPTARG ;;
    l) SELECTOR=$OPTARG ;;
    c) CONTAINER=$OPTARG ;;
    H) HOURS=$OPTARG ;;
    L) LINES_N=$OPTARG ;;
    a) ALL=1 ;;
    d) SRC=$OPTARG ;;
    s) SINCE=$OPTARG ;;
    e) UNTIL=$OPTARG ;;
    o) OUT=$OPTARG ;;
    x) CTX=${OPTARG%/}; CTX_SET=1 ;;
    I) ING_NS=$OPTARG ;;
    S) ING_SEL=$OPTARG ;;
    U) ING_FILTER=$OPTARG ;;
    h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done
case "$LINES_N$HOURS" in ''|*[!0-9]*) echo "bb-500-analyze: -L and -H take whole numbers" >&2; exit 2 ;; esac
for v in "$SINCE" "$UNTIL"; do
  case "$v" in
    ''|[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\ [0-9][0-9]:[0-9][0-9]) ;;
    *) echo "bb-500-analyze: times must look like '2026-12-09 05:30'" >&2; exit 2 ;;
  esac
done
[ -n "$ING_FILTER" ] || ING_FILTER="[$NAMESPACE-"

if command -v timeout >/dev/null 2>&1; then TMO=timeout
elif command -v gtimeout >/dev/null 2>&1; then TMO=gtimeout
else TMO=""; fi
# shellcheck disable=SC2086
k() { $KUBECTL --request-timeout=30s "$@"; }
# shellcheck disable=SC2086
kx() { if [ -n "$TMO" ]; then "$TMO" "$EXEC_TIMEOUT" $KUBECTL "$@"; else $KUBECTL "$@"; fi; }

[ -n "$OUT" ] || OUT="./bb-500-report-$(date +%Y%m%d-%H%M%S)"
W="$OUT/work"
mkdir -p "$W" "$OUT/logs" || { echo "bb-500-analyze: cannot create $OUT" >&2; exit 1; }
TAB=$(printf '\t')

# ------------------------------------------------------------ Get the logs
catlogs() {  # dir kind  -> rotated files first, then the current one; .gz is unpacked
  local d=$1 kind=$2 f
  if [ "$kind" = access ]; then
    set -- "$d"/atlassian-bitbucket-access-[0-9]*.log* "$d/atlassian-bitbucket-access.log"
  else
    set -- "$d"/atlassian-bitbucket-[0-9]*.log* "$d/atlassian-bitbucket.log"
  fi
  for f in "$@"; do
    [ -f "$f" ] || continue
    case "$f" in *.gz) gzip -dc "$f" ;; *) cat "$f" ;; esac
  done
}

if [ -n "$SRC" ]; then
  [ -d "$SRC" ] || { echo "bb-500-analyze: $SRC is not a directory" >&2; exit 1; }
  SRC=${SRC%/}
  find "$SRC" -type f \( -name 'atlassian-bitbucket-access.log' -o -name 'atlassian-bitbucket-access-[0-9]*.log*' -o -name 'access.log' \) 2>/dev/null \
    | sed 's#/[^/]*$##' | sort -u > "$W/dirs.txt"
  while IFS= read -r d; do
    rel=${d#"$SRC"}
    name=$(printf '%s' "$rel" | sed 's#^/##; s#[^A-Za-z0-9_.-]#_#g')
    [ -n "$name" ] || name=local
    case "$d" in "$OUT"/logs/*) continue ;; esac
    mkdir -p "$OUT/logs/$name"
    if [ -f "$d/access.log" ]; then
      cp "$d/access.log" "$OUT/logs/$name/access.log"
      if [ -f "$d/app.log" ]; then cp "$d/app.log" "$OUT/logs/$name/app.log"; else : > "$OUT/logs/$name/app.log"; fi
    else
      catlogs "$d" access > "$OUT/logs/$name/access.log"
      catlogs "$d" app > "$OUT/logs/$name/app.log"
    fi
  done < "$W/dirs.txt"
else
  # shellcheck disable=SC2086
  command -v ${KUBECTL%% *} >/dev/null 2>&1 || { echo "bb-500-analyze: '${KUBECTL%% *}' not found (or use -d)" >&2; exit 1; }
  pods=$(k get pods -n "$NAMESPACE" -l "$SELECTOR" --no-headers -o custom-columns=NAME:.metadata.name 2> "$W/pods.err")
  if [ -z "$pods" ]; then
    echo "bb-500-analyze: no pods match selector '$SELECTOR' in namespace '$NAMESPACE'." >&2
    head -n 3 "$W/pods.err" >&2
    exit 1
  fi
  # Sent to the pod on stdin: print the log files changed within MAXAGE seconds,
  # oldest first (.gz unpacked). For the access log, the request-start lines and
  # anything outside the -s/-e window are dropped there, so less crosses the wire.
  if [ "$ALL" = 1 ]; then MAXAGE=315360000; else MAXAGE=$(( HOURS * 3600 )); fi
  cat > "$W/pull.sh" <<'PULL_EOF'
kind=$1; maxage=$2; lines=$3; since=$4; until=$5
[ "$since" = - ] && since=""
[ "$until" = - ] && until=""
cd "${BITBUCKET_HOME:-/var/atlassian/application-data/bitbucket}/log" || exit 1
now=$(date +%s)
if [ "$kind" = access ]; then
  set -- atlassian-bitbucket-access-[0-9]*.log* atlassian-bitbucket-access.log
else
  set -- atlassian-bitbucket-[0-9]*.log* atlassian-bitbucket.log
fi
# oldest first, so that the line cap below keeps the newest lines
# shellcheck disable=SC2045
for f in $(ls -tr "$@" 2>/dev/null); do
  [ -f "$f" ] || continue
  m=$(stat -c %Y "$f" 2>/dev/null || echo "$now")
  [ $((now - m)) -le "$maxage" ] || continue
  case "$f" in *.gz) gzip -dc "$f" ;; *) cat "$f" ;; esac
done | awk -F' [|] ' -v s="$since" -v e="$until" -v kind="$kind" '
  kind != "access" { print; next }
  substr($3, 1, 1) == "i" { next }
  { t = substr($5, 1, 16) }
  (s == "" || t >= s) && (e == "" || t <= e)' | tail -n "$lines"
PULL_EOF
  for p in $pods; do
    mkdir -p "$OUT/logs/$p"
    echo "pulling logs from $p ..." >&2
    kx exec -i -n "$NAMESPACE" "$p" -c "$CONTAINER" -- sh -s -- access "$MAXAGE" "$LINES_N" "${SINCE:--}" "${UNTIL:--}" \
      < "$W/pull.sh" > "$OUT/logs/$p/access.log" 2> "$W/$p.access.err" \
      || echo "  warning: could not read the access log of $p: $(head -n 1 "$W/$p.access.err")" >&2
    kx exec -i -n "$NAMESPACE" "$p" -c "$CONTAINER" -- sh -s -- app "$MAXAGE" "$LINES_N" - - \
      < "$W/pull.sh" > "$OUT/logs/$p/app.log" 2> "$W/$p.app.err" \
      || echo "  warning: could not read the application log of $p: $(head -n 1 "$W/$p.app.err")" >&2
    [ -s "$OUT/logs/$p/access.log" ] || echo "  warning: no access log lines came back from $p (check -c, -H, -s and -e)" >&2
  done
fi

ls "$OUT/logs" > "$W/podlist.txt" 2>/dev/null
if [ ! -s "$W/podlist.txt" ]; then
  echo "bb-500-analyze: no Bitbucket access logs found." >&2
  exit 1
fi

# -------------------------------------------- Context path (if not at "/")
if [ "$CTX_SET" = 0 ]; then
  first=$(head -n 1 "$W/podlist.txt")
  CTX=$(awk -F' [|] ' '
    $2 ~ /^http/ && substr($3, 1, 1) == "o" {
      a = $6; gsub(/"/, "", a); split(a, p, " "); split(p[2], s, "/"); c[s[2]]++; n++
      if (n >= 5000) exit
    }
    END {
      for (x in c) if (c[x] > best) { best = c[x]; bx = x }
      if (n > 20 && best / n >= 0.9 && bx !~ /^(rest|scm|projects|users|plugins|s|status|mvc|admin|repos|download|login|dashboard|)$/) print "/" bx
    }' "$OUT/logs/$first/access.log" 2>/dev/null)
fi

# -------------------------------- Access log -> one tab-separated row per request
cat > "$W/conv.awk" <<'CONV_EOF'
function ua_family(ua,    l) {
  l = tolower(ua)
  if (l == "" || l == "-") return "(none)"
  if (l ~ /^git\//) return "git client"
  if (l ~ /jgit/) return "JGit"
  if (l ~ /jenkins/) return "Jenkins"
  if (l ~ /bamboo/) return "Bamboo"
  if (l ~ /atlassian/) return "Atlassian app"
  if (l ~ /curl/) return "curl"
  if (l ~ /python/) return "python"
  if (l ~ /go-http-client/) return "Go client"
  if (l ~ /okhttp|apache-httpclient|^java/) return "Java client"
  if (l ~ /node|axios/) return "Node client"
  if (l ~ /sourcetree|tortoise|gitkraken|vscode|intellij|visual studio/) return "desktop git tool"
  if (l ~ /mozilla|chrome|safari|edge/) return "browser"
  sub(/[\/ ].*$/, "", ua)
  return substr(ua, 1, 24)
}
# /projects/ABC/repos/my-repo/pull-requests/42/merge -> /projects/{..}/repos/{..}/pull-requests/{n}/merge
function norm(u,    n, seg, i, s, p, out) {
  sub(/[?#].*$/, "", u)
  if (ctx != "" && index(u, ctx "/") == 1) u = substr(u, length(ctx) + 1)
  n = split(u, seg, "/"); out = ""; p = ""
  if (seg[2] == "s") return "/s/*"
  if (seg[2] == "download") return "/download/*"
  if (seg[2] == "plugins" && seg[3] == "servlet") return "/plugins/servlet/" seg[4] (n > 4 ? "/*" : "")
  for (i = 2; i <= n; i++) {
    s = seg[i]
    if (s == "") continue
    if (p == "scm") { out = out "/{project}"; p = "scm2"; continue }
    if (p == "scm2") { out = out "/{repo}"; p = "-"; continue }
    if (p ~ /^(projects|repos|users|groups|branches|tags|keys|labels|hooks|webhooks|reports|annotations)$/) { out = out "/{..}"; p = "-"; continue }
    if (i < n && s ~ /^(browse|raw|files|diff|patch|last-modified|attachments|objects|archive)$/) { out = out "/" s "/*"; break }
    p = s
    if (s ~ /^[0-9]+$/) s = "{n}"
    else if (length(s) >= 7 && s ~ /^[0-9a-f]+$/) s = "{sha}"
    else if (s ~ /^~/) s = "{user}"
    else if (length(s) > 40 || s ~ /%/) s = "{x}"
    out = out "/" s
  }
  return (out == "" ? "/" : out)
}
function classify(u, full,    a) {
  if (u ~ /^\/scm\// || full ~ /\.git\//) {
    if (full ~ /info\/lfs|git-lfs/) return "git LFS (HTTP)"
    if (u ~ /git-receive-pack$/ || full ~ /service=git-receive-pack/) return "git push (HTTP)"
    if (u ~ /git-upload-pack$/) return "git clone/fetch (HTTP)"
    if (u ~ /info\/refs$/) return "git ref advertisement (HTTP)"
    return "git other (HTTP)"
  }
  if (u ~ /^\/rest\//) { split(u, a, "/"); return "REST " a[3] }
  if (u ~ /^\/plugins\/servlet\//) { split(u, a, "/"); return "plugin servlet " a[4] }
  if (u ~ /^\/admin/) return "admin UI"
  if (u ~ /^\/(login|logout|j_atl_security_check)/) return "login/logout"
  if (u ~ /^\/(projects|users|repos|dashboard|profile|account|plugins)(\/|$)/) return "web UI page"
  if (u ~ /^\/(s|download)\//) return "static resource"
  if (u == "/status") return "status probe"
  if (u ~ /^\/mvc\//) return "web UI (mvc)"
  if (u == "/") return "root"
  split(u, a, "/")
  return "other /" a[2]
}
BEGIN { FS = " [|] "; OFS = "\t" }
$2 !~ /^http/ { next }
substr($3, 1, 1) != "o" { next }
{
  t = substr($5, 1, 16)
  if (since != "" && t < since) next
  if (until != "" && t > until) next
  id = $3; c2 = substr(id, 2, 1)
  body = (c2 == "*" || c2 == "@") ? substr(id, 3) : substr(id, 2)
  nb = split(body, bp, "x"); conc = (nb >= 4) ? bp[nb] + 0 : 0
  a = $6; gsub(/"/, "", a); na = split(a, ap, " ")
  if (na >= 2) { method = ap[1]; url = ap[2] } else { method = "?"; url = a }
  np = norm(url); cls = classify(np, url)
  nq = split($7, qp, "\""); ua = (nq >= 4) ? qp[4] : ""
  ip = $1; sub(/,.*$/, "", ip)
  user = ($4 == "" ? "-" : $4)
  u2 = url; sub(/[?#].*$/, "", u2)
  print pod, t, $8 + 0, $12 + 0, user, ip, method, np, cls, ua_family(ua), body, conc, substr(u2, 1, 200), substr($5, 1, 19)
}
CONV_EOF

R="$W/req.tsv"
: > "$R"
while IFS= read -r p; do
  [ -f "$OUT/logs/$p/access.log" ] || continue
  awk -f "$W/conv.awk" -v pod="$p" -v since="$SINCE" -v until="$UNTIL" -v ctx="$CTX" "$OUT/logs/$p/access.log" >> "$R"
done < "$W/podlist.txt"
awk -F'\t' '$3 >= 500 && $3 <= 599' "$R" > "$W/err.tsv"
TOTAL=$(awk 'END { print NR }' "$R")
NERR=$(awk 'END { print NR }' "$W/err.tsv")
NPODS=$(awk -F'\t' '{ p[$1] = 1 } END { n = 0; for (x in p) n++; print n }' "$R")
{
  printf 'pod\tminute\tstatus\tresponse_ms\tuser\tclient_ip\tmethod\tendpoint\tclass\tclient\trequest_id\tconcurrent_requests\turl\ttime\n'
  cat "$W/err.tsv"
} > "$OUT/5xx-requests.tsv"

# ------------------------- Application log: exception behind each 5xx request
cat > "$W/corr.awk" <<'CORR_EOF'
function flush(    sig, rank) {
  if (curid == "") return
  if (cause != "") sig = cause; else if (exc != "") sig = exc; else sig = msg
  gsub(/[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]+/, "{id}", sig)
  gsub(/[0-9][0-9][0-9][0-9]+/, "N", sig)
  sig = substr(sig, 1, 170)
  rank = (lvl == "ERROR") ? 2 : 1
  if (!(curid in best) || rank > bestrank[curid]) { best[curid] = sig; bestrank[curid] = rank; besthead[curid] = substr(head, 1, 280) }
  curid = ""
}
FILENAME == idf { ids[$1] = 1; nids++; next }
/^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9]/ {
  flush(); lvl = $3
  if (lvl != "ERROR" && lvl != "WARN") next
  for (i = 4; i <= NF && i <= 14; i++) {
    c = substr($i, 1, 1)
    if ((c == "@" || c == "*") && (substr($i, 2) in ids)) { curid = substr($i, 2); break }
  }
  if (curid == "") next
  head = $0; exc = ""; cause = ""
  msg = $0; q = index(msg, " HTTP/")
  if (q) { msg = substr(msg, q); q = index(msg, "\" "); if (q) msg = substr(msg, q + 2) }
  else { q = index(msg, curid); msg = substr(msg, q + length(curid) + 1) }
  next
}
curid != "" {
  if (exc == "" && $0 ~ /^[A-Za-z_][A-Za-z0-9_.$]*(Exception|Error)/) exc = $0
  if ($0 ~ /^Caused by: /) cause = substr($0, 12)
}
END {
  flush(); m = 0
  for (id in best) { m++; cnt[best[id]]++; if (!(best[id] in ex)) ex[best[id]] = besthead[id] }
  print "#\t" (nids + 0) "\t" m
  for (s in cnt) print cnt[s] "\t" s "\t" ex[s]
}
CORR_EOF

# ---------------------------- Application log: known failure signatures
cat > "$W/sig.awk" <<'SIG_EOF'
function add(name, re) { nc++; cname[nc] = name; cre[nc] = re }
BEGIN {
  add("DATABASE", "database pool is exhausted|connection is not available, request timed out|cannotgetjdbcconnection|cannotcreatetransaction|unable to acquire jdbc connection|jdbcconnectionexception|sqltransientconnection|sqlnontransientconnection|sqlrecoverableexception|psqlexception|sqlserverexception|ora-[0-9]|deadlock|lock wait timeout|canceling statement|too many clients|remaining connection slots|i/o error occurred while sending to the backend|connection has been closed|dataaccessresourcefailure|querytimeoutexception|could not (open|get|obtain) (jdbc )?connection")
  add("FILE SYSTEM / DISK", "no space left on device|stale file handle|input/output error|read-only file system|too many open files|disk quota exceeded|index\\.lock|\\.lock.: file exists|filesystemexception|nosuchfileexception|accessdeniedexception|directorynotemptyexception|[^a-z]nfs[^a-z]|failed to (create|delete|write|rename) (file|directory|temp)")
  add("MEMORY / THREAD / PROCESS LIMIT", "outofmemoryerror|gc overhead limit|unable to create (new )?native thread|cannot allocate memory|error=12,|error=11,|resource temporarily unavailable|stackoverflowerror")
  add("THROTTLING / OVERLOAD", "ticket could not be acquired|resourcebusyexception|under heavy load|rejectedexecutionexception|queue (is )?full|rate limit|ratelimit|too many requests")
  add("GIT / MESH", "commandfailedexception|commandtimeoutexception|processtimeoutexception|exited with code [1-9]|statusruntimeexception|deadline_exceeded|resource_exhausted|unavailable: |fatal: |repository.*(corrupt|inconsistent)|bad object|missing (blob|tree|commit)|pack.*(corrupt|truncated)")
  add("CLUSTER (HAZELCAST)", "hazelcastinstancenotactive|hazelcast.*(not active|shut ?down)|operationtimeoutexception|targetnotmemberexception|memberleftexception|wrongtargetexception|split.?brain|removing member|member .*(left|removed|is dead)|cluster.*(lost|left)")
  add("SEARCH (OPENSEARCH / ELASTICSEARCH)", "opensearch|elasticsearch|nonodeavailable")
  add("USER DIRECTORY (LDAP / CROWD)", "ldap|crowd.*(unavailable|timed? ?out|failed)|operationfailedexception|communicationexception|directory.*(unavailable|timed? ?out|not reachable)")
  add("NETWORK / DNS (outbound calls)", "sockettimeoutexception|connectexception|unknownhostexception|noroutetohostexception|sslhandshakeexception|connection refused|connect timed out|read timed out|temporary failure in name resolution|name or service not known")
  add("CLIENT WENT AWAY (usually harmless)", "broken pipe|clientabortexception|eofexception|connection reset by peer|early eof|remote end hung up")
  add("APPLICATION / PLUGIN EXCEPTION", "nullpointerexception|illegalstateexception|illegalargumentexception|classcastexception|indexoutofbounds|concurrentmodificationexception|nosuchelementexception|unsupportedoperationexception|pluginexception|servletexception|uncaught|unhandled")
}
/^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9]/ {
  entry++; lvl = $3; t = substr($0, 1, 16)
  active = (lvl == "ERROR" || lvl == "WARN") && (since == "" || t >= since) && (until == "" || t <= until)
  if (active) { tot[lvl]++; head = substr($0, 1, 240); ts19 = substr($0, 1, 19) }
}
active {
  l = tolower($0)
  for (i = 1; i <= nc; i++)
    if (seen[i] != entry && l ~ cre[i]) {
      seen[i] = entry; n[i]++
      if (!(i in first)) { first[i] = ts19; ex[i] = head }
      last[i] = ts19
    }
  if ($0 ~ /^Caused by: / || $0 ~ /^[A-Za-z_][A-Za-z0-9_.$]*(Exception|Error)(:|$)/) {
    s = $0; sub(/^Caused by: /, "", s); sub(/[: ].*$/, "", s); exc[s]++
  }
}
END {
  print "T\t" (tot["ERROR"] + 0) "\t" (tot["WARN"] + 0)
  for (i = 1; i <= nc; i++) if (n[i] > 0) print "C\t" n[i] "\t" cname[i] "\t" first[i] "\t" last[i] "\t" ex[i]
  for (s in exc) print "X\t" exc[s] "\t" s
}
SIG_EOF

pct_line() {  # numbers on stdin -> "p50=.. p95=.. max=.."
  sort -n | awk '{ a[NR] = $1 } END {
    if (NR == 0) { print "n/a"; exit }
    i50 = int((NR + 1) / 2); i95 = int(NR * 0.95); if (i95 < 1) i95 = 1
    printf "p50=%d ms  p95=%d ms  max=%d ms", a[i50], a[i95], a[NR] }'
}
hint() { printf '%s\n' "- $*" >> "$W/hints.txt"; }
: > "$W/hints.txt"

# ------------------------------------------------------------------ Report
report() {
  echo "Bitbucket 5xx report   generated $(date '+%Y-%m-%d %H:%M:%S %z')"
  echo "Times below are as written in the logs (the pod's time zone, normally UTC)."
  [ -n "$CTX" ] && echo "Context path: $CTX"
  [ -n "$SINCE$UNTIL" ] && echo "Filter: ${SINCE:-start} -> ${UNTIL:-end}"
  echo

  if [ "$TOTAL" -eq 0 ]; then
    echo "No HTTP requests found in the access logs for this window."
    echo "Check the pod's log path (BITBUCKET_HOME/log) and the -s/-e filter."
    return 0
  fi

  echo "== 1. How many, and on which pod =="
  awk -F'\t' '{ if (mn == "" || $2 < mn) mn = $2; if ($2 > mx) mx = $2 } END { printf "Requests seen: %d between %s and %s\n", NR, mn, mx }' "$R"
  awk -F'\t' '
    { n[$1]++; if ($3 >= 500 && $3 <= 599) { e[$1]++; s[$1, $3]++; codes[$3] = 1 } }
    END {
      nc = 0; for (c in codes) cl[++nc] = c
      for (i = 1; i <= nc; i++) for (j = i + 1; j <= nc; j++) if (cl[j] < cl[i]) { t = cl[i]; cl[i] = cl[j]; cl[j] = t }
      printf "H\t%-30s %10s %8s %9s", "pod", "requests", "5xx", "5xx rate"
      for (i = 1; i <= nc; i++) printf " %7s", cl[i]
      printf "\n"
      for (p in n) {
        printf "R\t%-30s %10d %8d %8.3f%%", p, n[p], e[p], e[p] * 100 / n[p]
        for (i = 1; i <= nc; i++) printf " %7d", s[p, cl[i]]
        printf "\n"
      }
    }' "$R" | sort -t"$TAB" -k1,1 -k2,2 | cut -f2-
  echo

  if [ "$NERR" -eq 0 ]; then
    echo "No 5xx responses in Bitbucket's own access log for this window."
    hint "Bitbucket itself answered no request with a 5xx. If users still saw 500s, they were produced in front of Bitbucket (ingress controller, load balancer, service mesh) or by a pod whose log was not read (rotated away: use -a, or restarted with an emptyDir home). Compare the ingress log for the same minutes (-I)."
  else
    # --- pod skew
    if [ "$NPODS" -gt 1 ]; then
      awk -F'\t' -v tot="$TOTAL" -v nerr="$NERR" '
        { n[$1]++; if ($3 >= 500 && $3 <= 599) e[$1]++ }
        END { for (p in n) if (e[p] > be) { be = e[p]; bp = p }
              printf "%s\t%.0f\t%.0f\n", bp, be * 100 / nerr, n[bp] * 100 / tot }' "$R" > "$W/skew.txt"
      IFS="$TAB" read -r sk_pod sk_err sk_req < "$W/skew.txt"
      if [ "$sk_err" -ge 70 ] && [ "$sk_req" -lt 50 ]; then
        hint "$sk_err% of the 5xx came from pod $sk_pod, which handled only $sk_req% of the requests. That points at something local to that pod or its node (node pressure, local disk, that JVM, a cluster member out of sync). Compare its rows in pods.csv with the other pods."
      else
        hint "5xx are spread over the pods roughly like the traffic. That points away from one bad pod and towards something shared (database, shared home / NFS, search, user directory) or the requests themselves."
      fi
    fi

    echo "== 2. When =="
    awk -F'\t' '{ n[$2]++; if ($3 >= 500 && $3 <= 599) e[$2]++ } END { for (m in n) print m "\t" n[m] "\t" (e[m] + 0) }' "$R" | sort > "$W/minute.tsv"
    MIN_TOTAL=$(awk 'END { print NR }' "$W/minute.tsv")
    MIN_ERR=$(awk -F'\t' '$3 > 0 { c++ } END { print c + 0 }' "$W/minute.tsv")
    echo "Minutes with at least one 5xx: $MIN_ERR of $MIN_TOTAL minutes with traffic"
    echo "Worst minutes:"
    sort -t"$TAB" -k3,3nr -k1,1 "$W/minute.tsv" | head -n 10 \
      | awk -F'\t' '$3 > 0 { printf "  %s   5xx=%-5d of %-6d requests (%.1f%%)\n", $1, $3, $2, $3 * 100 / $2 }'
    # "bad minutes": at least 5 failures and at least 10% of that minute's requests failing
    awk -F'\t' -v n="$NERR" '$3 >= 5 && $3 * 10 >= $2 { c++; s += $3 } END { printf "%d\t%d\n", c, s * 100 / n }' "$W/minute.tsv" > "$W/burst.txt"
    IFS="$TAB" read -r BAD_MIN BAD_SHARE < "$W/burst.txt"
    TRICKLE=$(( MIN_ERR * 100 / MIN_TOTAL ))
    echo "Minutes in which 10% or more of the requests failed: $BAD_MIN (they hold $BAD_SHARE% of all 5xx)"
    if [ "$BAD_MIN" -gt 0 ] && [ "$BAD_SHARE" -ge 50 ]; then
      hint "Bursty: $BAD_SHARE% of all 5xx fall into just $BAD_MIN minute(s) in which a tenth or more of all requests failed. Short, heavy bursts mean a dependency dropped out or a resource ran out for a while. Line the worst minutes up with alerts.log / pods.csv, database failover or maintenance, and storage."
    elif [ "$TRICKLE" -ge 30 ]; then
      hint "Steady trickle: there is a 5xx in $TRICKLE% of all minutes, with no heavy bursts. That is less like an outage and more like one kind of request that keeps failing (see section 3)."
    fi
    echo
    echo "Per hour (last 48 shown):"
    awk -F'\t' '{ h = substr($1, 1, 13); n[h] += $2; e[h] += $3 } END { for (h in n) print h "\t" n[h] "\t" e[h] }' "$W/minute.tsv" \
      | sort | tail -n 48 > "$W/hour.tsv"
    awk -F'\t' 'FILENAME == ARGV[1] && FNR == NR { if ($3 > mx) mx = $3; next }
      { bar = ""; w = (mx > 0) ? int($3 * 40 / mx + 0.999) : 0; for (i = 0; i < w; i++) bar = bar "#"
        printf "  %s:00  requests=%-7d 5xx=%-5d %s\n", $1, $2, $3, bar }' "$W/hour.tsv" "$W/hour.tsv"
    echo
    echo "Minute of the hour with most 5xx (a strong peak suggests something scheduled):"
    awk -F'\t' '{ c[substr($2, 15, 2)]++ } END { for (m in c) print c[m] "\t" m }' "$W/err.tsv" | sort -rn | head -n 5 > "$W/moh.tsv"
    awk -F'\t' -v n="$NERR" '{ printf "  :%s  %d (%.0f%%)\n", $2, $1, $1 * 100 / n }' "$W/moh.tsv"
    ERR_HOURS=$(awk -F'\t' '{ h[substr($2, 1, 13)] = 1 } END { n = 0; for (x in h) n++; print n }' "$W/err.tsv")
    MOH_TOP3=$(head -n 3 "$W/moh.tsv" | awk -F'\t' '{ s += $1 } END { print s + 0 }')
    if [ "$ERR_HOURS" -ge 3 ] && [ $(( MOH_TOP3 * 100 / NERR )) -ge 50 ]; then
      hint "Periodic: across $ERR_HOURS different hours, $(( MOH_TOP3 * 100 / NERR ))% of the 5xx fall on the same three minutes of the hour (around :$(head -n 1 "$W/moh.tsv" | cut -f2)). Look for something on a schedule: CI polling or nightly builds, backups, mirror or directory sync, database maintenance, a Kubernetes CronJob."
    fi
    echo

    echo "== 3. Which Bitbucket action =="
    echo "By type of request:"
    awk -F'\t' '{ n[$9]++; if ($3 >= 500 && $3 <= 599) e[$9]++ }
      END { for (c in e) printf "%d\t%d\t%.2f\t%s\n", e[c], n[c], e[c] * 100 / n[c], c }' "$R" | sort -rn | head -n 12 \
      | awk -F'\t' '{ printf "  %6d 5xx of %8d (%6.2f%% fail)  %s\n", $1, $2, $3, $4 }'
    echo
    echo "By endpoint (project, repository and ids replaced by placeholders):"
    awk -F'\t' '{ k = $7 " " $8; n[k]++; if ($3 >= 500 && $3 <= 599) e[k]++ }
      END { for (c in e) printf "%d\t%d\t%.2f\t%s\n", e[c], n[c], e[c] * 100 / n[c], c }' "$R" | sort -rn > "$W/endpoint.tsv"
    head -n 15 "$W/endpoint.tsv" | awk -F'\t' '{ printf "  %6d 5xx of %8d (%6.2f%% fail)  %s\n", $1, $2, $3, $4 }'
    IFS="$TAB" read -r ep_err _ ep_rate ep_name < "$W/endpoint.tsv"
    ep_share=$(( ep_err * 100 / NERR ))
    ep_rate_i=${ep_rate%.*}
    if [ "$ep_share" -ge 60 ]; then
      if [ "$ep_rate_i" -ge 50 ]; then
        hint "$ep_share% of the 5xx are '$ep_name', and that endpoint fails $ep_rate% of the times it is called. That is not an intermittent infrastructure problem: it is a bug, an app (plugin) or bad data behind that URL. Section 5 shows the exception."
      else
        hint "$ep_share% of the 5xx are '$ep_name', which normally works (fails $ep_rate% of the time). That operation is running into a limit now and then: a timeout, a lock, a very large repository or pull request, or a dependency it needs."
      fi
    else
      hint "No single endpoint dominates (the top one has $ep_share% of the 5xx). When many unrelated URLs fail together, suspect a shared resource (database connections, storage, memory, CPU) rather than one feature."
    fi
    echo

    echo "== 4. Who and what client =="
    echo "By user:"
    awk -F'\t' '{ n[$5]++; if ($3 >= 500 && $3 <= 599) e[$5]++ } END { for (c in e) printf "%d\t%d\t%s\n", e[c], n[c], c }' "$R" | sort -rn > "$W/user.tsv"
    head -n 10 "$W/user.tsv" | awk -F'\t' '{ printf "  %6d 5xx of %8d requests  %s\n", $1, $2, $3 }'
    IFS="$TAB" read -r us_err us_tot us_name < "$W/user.tsv"
    us_eshare=$(( us_err * 100 / NERR )); us_rshare=$(( us_tot * 100 / TOTAL ))
    # only worth a remark when the account fails far more often than its share of the traffic explains
    if [ "$us_eshare" -ge 60 ] && [ "$us_eshare" -ge $(( us_rshare * 2 )) ] && [ "$us_name" != "-" ]; then
      hint "$us_eshare% of the 5xx belong to user '$us_name', who sends only $us_rshare% of the requests. One account behind most errors is usually a build or integration user: check what that job does and whether it fires many requests at once."
    fi
    echo "By client address:"
    awk -F'\t' '{ n[$6]++; if ($3 >= 500 && $3 <= 599) e[$6]++ } END { for (c in e) printf "%d\t%d\t%s\n", e[c], n[c], c }' "$R" | sort -rn | head -n 8 \
      | awk -F'\t' '{ printf "  %6d 5xx of %8d requests  %s\n", $1, $2, $3 }'
    echo "By client type:"
    awk -F'\t' '{ n[$10]++; if ($3 >= 500 && $3 <= 599) e[$10]++ } END { for (c in e) printf "%d\t%d\t%s\n", e[c], n[c], c }' "$R" | sort -rn | head -n 8 \
      | awk -F'\t' '{ printf "  %6d 5xx of %8d requests  %s\n", $1, $2, $3 }'
    echo

    echo "== 5. Why: the exception behind the failed requests =="
    : > "$W/corr.all"
    while IFS= read -r p; do
      [ -s "$OUT/logs/$p/app.log" ] || continue
      awk -F'\t' -v p="$p" '$1 == p { print $11 }' "$W/err.tsv" | sort -u > "$W/ids.txt"
      [ -s "$W/ids.txt" ] || continue
      awk -f "$W/corr.awk" -v idf="$W/ids.txt" "$W/ids.txt" "$OUT/logs/$p/app.log" >> "$W/corr.all"
    done < "$W/podlist.txt"
    C_IDS=$(awk -F'\t' '$1 == "#" { s += $2 } END { print s + 0 }' "$W/corr.all")
    C_HIT=$(awk -F'\t' '$1 == "#" { s += $3 } END { print s + 0 }' "$W/corr.all")
    echo "$C_HIT of $C_IDS failed requests have an ERROR/WARN entry with the same request id in atlassian-bitbucket.log."
    if [ "$C_HIT" -gt 0 ]; then
      awk -F'\t' '$1 != "#" { c[$2] += $1; if (!($2 in ex)) ex[$2] = $3 } END { for (s in c) print c[s] "\t" s "\t" ex[s] }' "$W/corr.all" \
        | sort -rn | head -n 12 | awk -F'\t' '{ printf "  %5d x  %s\n           e.g. %s\n", $1, $2, $3 }'
    fi
    if [ "$C_IDS" -gt 0 ] && [ $(( C_HIT * 100 / C_IDS )) -lt 30 ]; then
      hint "Most failed requests left no ERROR/WARN with their request id in atlassian-bitbucket.log. Then the status was set on purpose rather than by a crash (throttling answers, an app servlet returning 500, a proxied call failing), or the log was not pulled far enough back (-L / -a). Search the log for one request id from 5xx-requests.tsv by hand."
    fi
    echo

    echo "== 6. How the failures behave =="
    printf '  response time, 5xx only:     %s\n' "$(cut -f4 "$W/err.tsv" | pct_line)"
    printf '  response time, all requests: %s\n' "$(cut -f4 "$R" | pct_line)"
    echo "  how long the 5xx requests ran:"
    awk -F'\t' -v n="$NERR" '
      BEGIN {
        lim[1] = 100; lab[1] = "under 0.1 s   failed at once: exception, bad data, or a dependency refusing immediately"
        lim[2] = 1000; lab[2] = "0.1 - 1 s"
        lim[3] = 5000; lab[3] = "1 - 5 s"
        lim[4] = 14000; lab[4] = "5 - 14 s"
        lim[5] = 17000; lab[5] = "14 - 17 s     about 15 s is how long Bitbucket waits for a free database connection"
        lim[6] = 29000; lab[6] = "17 - 29 s"
        lim[7] = 31000; lab[7] = "29 - 31 s     a 30 s timeout somewhere (downstream call, proxy or client)"
        lim[8] = 59000; lab[8] = "31 - 59 s"
        lim[9] = 61000; lab[9] = "59 - 61 s     a 60 s timeout, the usual proxy / ingress read timeout"
        lim[10] = 295000; lab[10] = "1 - 5 min"
        lim[11] = 305000; lab[11] = "about 5 min   the default queue timeout for git hosting tickets"
        lab[12] = "over 5 min"
      }
      { for (i = 1; i <= 11; i++) if ($4 < lim[i]) break; b[i]++ }
      END { for (i = 1; i <= 12; i++) if (b[i] > 0) printf "  %6d (%3.0f%%)  %s\n", b[i], b[i] * 100 / n, lab[i]
            printf "%d\t%d\t%d\n", b[1] * 100 / n, b[5] * 100 / n, b[11] * 100 / n > hf }' hf="$W/timing.txt" "$W/err.tsv"
    IFS="$TAB" read -r t_fast t_db t_ticket < "$W/timing.txt"
    [ "$t_db" -ge 30 ] && hint "$t_db% of the 5xx ran for about 15 seconds, which is how long Bitbucket waits for a free connection from its database pool. Look for 'database pool is exhausted' in section 7 and run bb-db-check.sh while it happens."
    [ "$t_ticket" -ge 30 ] && hint "$t_ticket% of the 5xx ran for about 5 minutes, the default time a git request may queue for a hosting ticket. The node cannot keep up with clone/fetch load: check CPU throttling and git process counts in pods.csv, and CI polling."
    [ "$t_fast" -ge 70 ] && hint "$t_fast% of the 5xx failed in under 0.1 s. Fast failures are not timeouts or slowness: something threw an exception straight away or refused the request (see section 5)."
    awk -F'\t' '{ s += $12; if ($12 > mx) mx = $12; if ($3 >= 500 && $3 <= 599) { se += $12; ne++ } }
      END { a = s / NR; e = (ne ? se / ne : 0)
            printf "  requests in flight when a request started: %.1f on average for all, %.1f for those that ended in 5xx (peak %d)\n", a, e, mx
            printf "%.0f\t%.0f\n", a * 10, e * 10 > hf }' hf="$W/conc.txt" "$R"
    IFS="$TAB" read -r c_all c_err < "$W/conc.txt"
    if [ "$c_err" -ge 100 ] && [ "$c_err" -ge $(( c_all * 2 )) ]; then
      hint "Requests that ended in 5xx started when about $(( c_err / 10 )) requests were in flight, against $(( c_all / 10 )) normally. The errors come with load peaks."
    fi
    echo
  fi

  echo "== 7. Error signatures in atlassian-bitbucket.log (ERROR and WARN entries) =="
  while IFS= read -r p; do
    [ -s "$OUT/logs/$p/app.log" ] && cat "$OUT/logs/$p/app.log"
  done < "$W/podlist.txt" > "$W/app.all"
  if [ ! -s "$W/app.all" ]; then
    echo "  no application log available"
  else
    awk -f "$W/sig.awk" -v since="$SINCE" -v until="$UNTIL" "$W/app.all" > "$W/sig.out"
    rm -f "$W/app.all"
    awk -F'\t' '$1 == "T" { printf "  %d ERROR and %d WARN entries in the window\n", $2, $3 }' "$W/sig.out"
    awk -F'\t' '$1 == "C"' "$W/sig.out" | sort -t"$TAB" -k2,2nr > "$W/cat.tsv"
    if [ -s "$W/cat.tsv" ]; then
      awk -F'\t' '{ printf "  %6d  %-36s first %s  last %s\n          e.g. %s\n", $2, $3, $4, $5, $6 }' "$W/cat.tsv"
      top=$(awk -F'\t' '$3 !~ /CLIENT WENT AWAY/ { printf "%s%s (%d)", sep, $3, $2; sep = ", "; if (++k == 3) exit }' "$W/cat.tsv")
      [ -n "$top" ] && hint "Most frequent error signatures in the application log: $top. The category with entries at the same minutes as the 5xx is your lead; README.md lists what each one usually means."
    else
      echo "  none of the known signatures found"
    fi
    echo
    echo "Most frequent exception classes:"
    awk -F'\t' '$1 == "X" { print $2 "\t" $3 }' "$W/sig.out" | sort -rn | head -n 15 | awk -F'\t' '{ printf "  %6d  %s\n", $1, $2 }'
  fi
  echo

  if [ -n "$ING_NS" ] && [ -z "$SRC" ]; then
    echo "== 8. Ingress controller (ingress-nginx default log format) =="
    if k logs -n "$ING_NS" -l "$ING_SEL" --tail="$LINES_N" --max-log-requests=20 > "$W/ingress.log" 2> "$W/ingress.err" && [ -s "$W/ingress.log" ]; then
      awk -v filt="$ING_FILTER" '
        index($0, filt) == 0 { next }
        { n = split($0, q, "\""); if (n < 3) next
          split(q[3], a, " "); st = a[1] + 0; tot++
          if (st < 500 || st > 599) next
          e++; up = $(NF - 1)
          # nginx also writes 502/504 into the upstream status when the pod never answered
          if (st == 502) { own++; c["502  made by the ingress: the connection to the pod failed (pod restarting, killed or not listening)"]++ }
          else if (st == 504) { own++; c["504  made by the ingress: the pod did not answer within the proxy timeout"]++ }
          else if (up + 0 == st) { app++; c[st "  answered by Bitbucket and passed through"]++ }
          else if (st == 503) { own++; c["503  made by the ingress: no Ready pod to send the request to"]++ }
          else { own++; c[st "  made by the ingress (upstream status " up ")"]++ } }
        END {
          printf "  %d requests matching %s, %d with 5xx\n", tot, filt, e
          for (x in c) printf "  %6d x %s\n", c[x], x
          printf "%d\t%d\n", app, own > hf
        }' hf="$W/ing.txt" "$W/ingress.log"
      if [ -s "$W/ing.txt" ]; then
        IFS="$TAB" read -r i_app i_own < "$W/ing.txt"
        [ "$i_own" -gt 0 ] && hint "The ingress produced $i_own 5xx by itself and passed $i_app through from Bitbucket. Ingress-made errors mean a pod was unreachable, restarting, not Ready or slower than the proxy timeout: check restarts and readiness in alerts.log and events.log, and the proxy timeout against section 6."
      fi
    else
      echo "  could not read ingress logs from namespace $ING_NS with selector $ING_SEL: $(head -n 1 "$W/ingress.err" 2>/dev/null)"
    fi
    echo
  fi

  echo "== What this points to =="
  if [ -s "$W/hints.txt" ]; then cat "$W/hints.txt"; else echo "- nothing conclusive; widen the window (-a, -s, -e)"; fi
  echo
  echo "Files: $OUT/report.txt  $OUT/5xx-requests.tsv  $OUT/logs/"
}

report | tee "$OUT/report.txt"
