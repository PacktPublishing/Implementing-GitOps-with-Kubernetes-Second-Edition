#!/usr/bin/env bash
# Offline checks for the chapter 5 examples. Needs no cluster and changes nothing.
#   ./validate.sh    YAML syntax, kustomize builds, Helm renders, script syntax, Bash 3.2 rules
# Exit code: 0 = all checks passed.
set -euo pipefail
cd "$(dirname "$0")"
fail=0
pass() { printf '\033[1;32mok\033[0m   %s\n' "$*"; }
bad()  { printf '\033[1;31mFAIL\033[0m %s\n' "$*"; fail=1; }

# 1. Every YAML file parses (Helm templates excluded: they are not plain YAML).
n=0
while IFS= read -r f; do
  yq -e 'true' "$f" >/dev/null 2>&1 || bad "YAML does not parse: $f"
  n=$((n + 1))
done < <(find . -name '*.yaml' -not -path './.work/*' -not -path '*/templates/*')
pass "$n YAML files parse"

# 2. Kustomize overlays build.
for o in chapter-5-effective-git-repository-strategies/folders-for-environments/overlays/*; do
  kubectl kustomize "$o" >/dev/null 2>&1 && pass "kustomize build $o" || bad "kustomize build $o"
done

# 3. Helm umbrella charts render (downloads the dependencies into a temp folder).
chapter-5-building-a-service-catalog-for-kubernetes/run.sh validate || bad "service catalog charts"
tmp=$(mktemp -d); cp -R chapter-5-scale-with-applicationset-generators/traefik-applicationset-example "$tmp/t"
if helm dependency build "$tmp/t" >/dev/null 2>&1 &&
   helm template traefik "$tmp/t" -f "$tmp/t/values.yaml" -f "$tmp/t/custom/traefik/values.yaml" >/dev/null 2>&1; then
  pass "generators example: traefik umbrella chart renders"
else bad "generators example: traefik umbrella chart"; fi
rm -rf "$tmp"

# 4. Scripts: syntax and macOS Bash 3.2 rules.
while IFS= read -r f; do
  bash -n "$f" || bad "bash -n $f"
  if grep -nE '^[^#]*(mapfile|readarray|declare -A|local -A|\$\{[a-zA-Z_]+,,\}|\$\{[a-zA-Z_]+\^\^\})' "$f" >/dev/null; then
    bad "not Bash 3.2 compatible: $f"
  fi
done < <(find . -name '*.sh' -not -path './.work/*')
pass "shell scripts: syntax and Bash 3.2 rules"

# 5. No leftover typo URLs or SSH URLs to the book repository.
if grep -rnE 'git@github.com:PacktPublishing|\.gitt\b' --include '*.yaml' . >/dev/null; then bad "old repository URL found"; else pass "repository URLs"; fi

# 6. Images: the examples use the lab image (localhost:18550/simple-webapp), built from 00-lab/simple-webapp.
if grep -rnE 'ghcr.io/la-cc|artemla/' --include '*.yaml' --include '*.sh' --exclude validate.sh --exclude-dir .work . >/dev/null; then
  bad "personal image found (use localhost:18550/simple-webapp)"
else pass "no personal images"; fi
python3 -I -m py_compile 00-lab/simple-webapp/app.py 2>/dev/null && pass "simple-webapp: app.py compiles" || bad "simple-webapp: app.py"
rm -rf 00-lab/simple-webapp/__pycache__
tags=$(grep -rhoE 'localhost:18550/simple-webapp:[A-Za-z0-9._-]+' --include '*.yaml' --include '*.sh' --exclude-dir .work . | sed 's/.*://' | sort -u)
. 00-lab/versions.env
for t in $tags; do
  [[ " $SIMPLE_WEBAPP_TAGS " == *" $t "* ]] || bad "tag $t is used but not built (SIMPLE_WEBAPP_TAGS in 00-lab/versions.env)"
done
pass "simple-webapp tags used: $(echo $tags | tr '\n' ' ')"

exit $fail
