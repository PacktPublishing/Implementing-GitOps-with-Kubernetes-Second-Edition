#!/usr/bin/env bash
# Chapter 3 hands-on steps that run locally (the GitHub UI steps need a GitHub account and a human).
#   ./run.sh            all three parts below
#   ./run.sh git        "Creating and cloning a Git repository" + "A basic Git commit-status-push loop"
#                       in .work/Chapter_3 (never touches your global Git config)
#   ./run.sh workflow   lint .github/workflows/docker-image.yml (actionlint if installed, else yq)
#   ./run.sh build      run the workflow's `docker build` line locally, then run the image and curl it
#   ./run.sh clean      remove .work/, the ch03-* container and images
# Works with macOS Bash 3.2.
set -euo pipefail
cd "$(dirname "$0")"
WORK=.work
WORKFLOW=.github/workflows/docker-image.yml
IMAGE=ch03-image; NAME=ch03-hello; PORT=${CH03_PORT:-18300}
say() { printf '\n\033[1;35m==> %s\033[0m\n' "$*"; }
ok()  { printf '\033[1;32m    ok\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m    x\033[0m %s\n' "$*" >&2; exit 1; }
# Identity for the demo repository only (the book uses git config --global; we don't change yours).
g() { git -c user.name="Your Name" -c user.email="you@example.com" -c init.defaultBranch=master \
          -c advice.defaultBranchName=false "$@"; }

part_git() {
  rm -rf "$WORK/Chapter_3" "$WORK/Chapter_3-clone"; mkdir -p "$WORK/Chapter_3"
  say "git init (in $WORK/Chapter_3)"
  (cd "$WORK/Chapter_3" && g init && ls -a && ls -a .git)
  say "git status / add / commit"
  (cd "$WORK/Chapter_3"
   g status
   echo 'The content of this file will be committed.' > README
   g status --short
   g add README
   g status --short
   g commit -q -m "Add the README file."
   g log --oneline)
  say "git clone (a local clone of the repository above instead of the book's GitHub URL; no network needed)"
  g clone -q "$WORK/Chapter_3" "$WORK/Chapter_3-clone"
  (cd "$WORK/Chapter_3-clone" && g log --oneline && g remote -v)
  ok "local Git loop done"
}

part_workflow() {
  say "lint $WORKFLOW"
  if command -v actionlint >/dev/null 2>&1; then actionlint "$WORKFLOW"; ok "actionlint: no findings"
  elif command -v yq >/dev/null 2>&1; then yq -e '.jobs.build.steps' "$WORKFLOW" >/dev/null; ok "valid YAML (install actionlint for a real check)"
  else printf '    skipped: neither actionlint nor yq installed\n'; fi
}

part_build() {
  # The exact build line from the workflow, with the image name changed to ch03-image.
  local line; line=$(sed -n 's/^ *run: *\(docker build .*\)$/\1/p' "$WORKFLOW")
  [[ -n "$line" ]] || die "no 'run: docker build ...' line in $WORKFLOW"
  line=${line//my-image-name/$IMAGE}
  say "$line   (the workflow's build step)"
  eval "$line" >/dev/null 2>"$WORK/build.log" || { cat "$WORK/build.log" >&2; die "docker build failed"; }
  local tag; tag=$(docker images --format '{{.Tag}}' "$IMAGE" | sort -rn | head -1)
  docker tag "$IMAGE:$tag" "$IMAGE:local"
  for t in $(docker images --format '{{.Tag}}' "$IMAGE"); do [[ "$t" == local ]] || docker rmi -f "$IMAGE:$t" >/dev/null; done
  ok "built $IMAGE:$tag (kept as $IMAGE:local; old tags removed)"

  say "docker run -p 127.0.0.1:$PORT:8080 $IMAGE:local"
  docker rm -f "$NAME" >/dev/null 2>&1 || true
  docker run -d --name "$NAME" -p "127.0.0.1:$PORT:8080" "$IMAGE:local" >/dev/null
  for _ in $(seq 1 30); do curl -fs "http://127.0.0.1:$PORT/" >/dev/null 2>&1 && break; sleep 1; done
  printf '    GET /             -> %s\n' "$(curl -fsS "http://127.0.0.1:$PORT/")"
  printf '    GET /name/GitOps  -> %s\n' "$(curl -fsS "http://127.0.0.1:$PORT/name/GitOps")"
  [[ "$(curl -fsS "http://127.0.0.1:$PORT/")" == "Hello, World!" ]] || die "unexpected answer"
  if [[ "${KEEP:-0}" == 1 ]]; then ok "container $NAME left running on http://127.0.0.1:$PORT"
  else docker rm -f "$NAME" >/dev/null; ok "image works (container removed)"; fi
}

mkdir -p "$WORK"
case "${1:-all}" in
  git) part_git ;;
  workflow) part_workflow ;;
  build) part_build ;;
  all) part_git; part_workflow; part_build ;;
  clean) docker rm -f "$NAME" >/dev/null 2>&1 || true
         for t in $(docker images --format '{{.Repository}}:{{.Tag}}' "$IMAGE"); do docker rmi -f "$t" >/dev/null; done
         rm -rf "$WORK"; ok "removed .work/, container $NAME, images $IMAGE:*" ;;
  *) die "usage: ./run.sh [all|git|workflow|build|clean]" ;;
esac
