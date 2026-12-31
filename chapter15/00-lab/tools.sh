#!/usr/bin/env bash
# Checks the tools the demos need and downloads the engine CLIs into chapter15/.bin.
# Nothing is installed system-wide.
source "$(dirname "$0")/lib.sh"

os=$(uname -s | tr '[:upper:]' '[:lower:]')
arch=$(uname -m); [[ $arch == x86_64 ]] && arch=amd64; [[ $arch == aarch64 ]] && arch=arm64
BIN="$CH15_DIR/.bin"; mkdir -p "$BIN"

say "Required base tools"
for t in docker kind kubectl helm git curl jq yq; do
  if command -v "$t" >/dev/null; then info "ok       $t"; else info "MISSING  $t  (install it first)"; missing=1; fi
done
[[ -z "${missing:-}" ]] || exit 1

fetch() { # name url [tar member]
  local name=$1 url=$2 member=${3:-}
  if [[ -x "$BIN/$name" ]]; then info "ok       $name (in .bin)"; return; fi
  info "download $name"
  if [[ -n $member ]]; then
    curl -fsSL "$url" | tar -xz -C "$BIN" "$member"
    [[ "$member" == "$name" ]] || mv "$BIN/$member" "$BIN/$name"
  else
    curl -fsSL -o "$BIN/$name" "$url"
  fi
  chmod +x "$BIN/$name"
}

say "Engine CLIs (into $BIN)"
fetch flux       "https://github.com/fluxcd/flux2/releases/download/v${FLUX_CLI_VERSION}/flux_${FLUX_CLI_VERSION}_${os}_${arch}.tar.gz" flux
fetch argocd     "https://github.com/argoproj/argo-cd/releases/download/${ARGOCD_CLI_VERSION}/argocd-${os}-${arch}"
fetch kargo      "https://github.com/akuity/kargo/releases/download/v${KARGO_VERSION}/kargo-${os}-${arch}"
fetch sveltosctl "https://github.com/projectsveltos/sveltosctl/releases/download/${SVELTOSCTL_VERSION}/sveltosctl-${os}-${arch}"
fetch flux-operator-mcp "https://github.com/controlplaneio-fluxcd/flux-operator/releases/download/v${FLUX_OPERATOR_VERSION}/flux-operator-mcp_${FLUX_OPERATOR_VERSION}_${os}_${arch}.tar.gz" flux-operator-mcp

say "Versions"
flux version --client 2>/dev/null | head -1
argocd version --client --short 2>/dev/null | head -1
kargo version --client 2>/dev/null | head -1 || true
sveltosctl version 2>/dev/null | head -1 || true
