# Shared helpers for the chapter 2 scripts. Source it, do not run it.
# shellcheck disable=SC2034  # variables are used by the scripts that source this file
# shellcheck shell=bash
# Works with macOS Bash 3.2: no mapfile, no associative arrays, no ${var,,}.

set -euo pipefail

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CH02_DIR="$(cd "$LAB_DIR/.." && pwd)"
WORK_DIR="$CH02_DIR/.work"
# shellcheck source=versions.env
source "$LAB_DIR/versions.env"

# The example cluster has its own kubeconfig file. The scripts never touch
# ~/.kube/config and never change your current context.
KCFG="$WORK_DIR/kind.kubeconfig"
CTX="kind-$CLUSTER"
NS=gitops-kubernetes

# The upstream kubara binary (see KUBARA_VERSION). Override with KUBARA_BIN=/path/to/kubara.
KUBARA_BIN="${KUBARA_BIN:-kubara}"
# Platform repository of the kubara bootstrap (30); kubara writes .local/kind.kubeconfig there
KUBARA_REPO="$WORK_DIR/kubara-platform"
KUBARA_KCFG="$KUBARA_REPO/.local/kind.kubeconfig"
KUBARA_CTX="kind-$KUBARA_CLUSTER"

say()  { printf '\n\033[1;35m==> %s\033[0m\n' "$*"; }
info() { printf '    %s\n' "$*"; }
ok()   { printf '\033[1;32m    ok\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m    !\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m    x\033[0m %s\n' "$*" >&2; exit 1; }
need() { local c; for c in "$@"; do command -v "$c" >/dev/null 2>&1 || die "missing tool: $c (see ./doctor.sh)"; done; }

# kubectl against the example cluster only
k() { kubectl --kubeconfig "$KCFG" --context "$CTX" "$@"; }

# (no "kind ... | grep -q": with pipefail, grep -q closing the pipe early fails the pipeline)
cluster_exists() { local all; all=$(kind get clusters 2>/dev/null || true); printf '%s\n' "$all" | grep -x "$1" >/dev/null; }

# Starts a port-forward in the background, records its PID in .work/pf-<name>.pid,
# and waits until the local port answers. Stop it with stop_port_forward <name>.
# port_forward <name> <local port> kubectl ... port-forward ...
# Pass the kubectl binary, not a shell function: then $! is the kubectl PID and
# stop_port_forward really stops it (a function would run in a subshell).
port_forward() {
  local name=$1 port=$2; shift 2
  stop_port_forward "$name"
  mkdir -p "$WORK_DIR"
  "$@" >"$WORK_DIR/pf-$name.log" 2>&1 &
  echo $! >"$WORK_DIR/pf-$name.pid"
  disown $! 2>/dev/null || true
  local i
  for i in $(seq 1 30); do
    if curl -s -o /dev/null "http://127.0.0.1:$port/" 2>/dev/null || curl -sk -o /dev/null "https://127.0.0.1:$port/" 2>/dev/null; then return 0; fi
    sleep 1
  done
  cat "$WORK_DIR/pf-$name.log" >&2
  die "port-forward $name on 127.0.0.1:$port did not come up"
}

stop_port_forward() {
  local f="$WORK_DIR/pf-$1.pid"
  if [[ -f "$f" ]]; then
    kill "$(cat "$f")" 2>/dev/null || true
    rm -f "$f"
  fi
}

# Calls a NodePort from inside the kind node (kind does not publish NodePorts to the host).
# node_curl <nodePort> [path]
node_curl() { docker exec "$CLUSTER-control-plane" curl -fsS "http://localhost:$1${2:-/}"; }

# A random 20-character password (lab only; stored under .work/, never committed).
# (openssl instead of "tr </dev/urandom | head": that pipe fails under pipefail with SIGPIPE)
randpw() { openssl rand -base64 30 | tr -dc 'A-Za-z0-9' | cut -c1-20; }

# version_ge <have> <want>: true if version <have> >= <want> (numeric, dot-separated, leading "v" ignored).
version_ge() {
  awk -v a="${1#v}" -v b="${2#v}" 'BEGIN { n = split(a, x, "."); m = split(b, y, "."); if (m > n) n = m
    for (i = 1; i <= n; i++) { if (x[i] + 0 > y[i] + 0) exit 0; if (x[i] + 0 < y[i] + 0) exit 1 } exit 0 }'
}

# The version of the installed kubara, for example 0.19.0 (empty if kubara is missing).
kubara_version() { "$KUBARA_BIN" --version 2>/dev/null | sed -nE 's/.*v([0-9][0-9.]*).*/\1/p' | head -1 || true; }
