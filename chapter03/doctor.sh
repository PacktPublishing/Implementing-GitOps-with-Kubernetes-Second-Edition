#!/usr/bin/env bash
# Preflight checks for the chapter 3 examples. --json prints one JSON object per check.
# FAIL blocks ./run.sh; WARN only matters for the part it names.
set -uo pipefail
cd "$(dirname "$0")" || exit 1
JSON=0; [[ "${1:-}" == "--json" ]] && JSON=1; fail=0
check() { # <name> <0 ok | 1 fail | 2 warn> <detail>
  local st=OK; case $2 in 0) ;; 2) st=WARN ;; *) st=FAIL; fail=1 ;; esac
  if (( JSON )); then printf '{"check":"%s","state":"%s","detail":"%s"}\n' "$1" "$st" "$3"
  else printf '%-5s %-11s %s\n' "$st" "$1" "$3"; fi
}
have() { command -v "$1" >/dev/null 2>&1; }
have git;    check git $? "$(git --version 2>/dev/null) (run.sh git)"
have docker; check docker $? "$(docker --version 2>/dev/null | head -1) (run.sh build)"
docker info >/dev/null 2>&1; check daemon $? "Docker daemon reachable (run.sh build)"
have curl;   check curl $? "$(curl --version 2>/dev/null | head -1 | cut -d' ' -f1-2)"
p=${CH03_PORT:-18300}; ! (lsof -iTCP:"$p" -sTCP:LISTEN >/dev/null 2>&1); check port $? "127.0.0.1:$p free (CH03_PORT to change)"
if have actionlint; then check actionlint 0 "$(actionlint --version 2>/dev/null | head -1) (run.sh workflow)"
elif have yq; then check actionlint 2 "missing; run.sh workflow falls back to a YAML check with yq"
else check actionlint 2 "missing (and no yq); run.sh workflow is skipped"; fi
if have gh; then check gh 0 "optional: GitHub CLI for the GitHub flow steps in README.md"
else check gh 2 "optional: GitHub CLI not installed; use the GitHub web UI as in the book"; fi
# The chapter reuses the chapter 2 files. Warn if the copies drift apart.
same=0; for f in dockerfile requirements.txt app.py; do cmp -s "$f" "../chapter02/Docker_Hello_World/$f" || same=2; done
check ch02-files $same "dockerfile, requirements.txt, app.py equal ../chapter02/Docker_Hello_World"
exit $fail
