#!/usr/bin/env bash
# Checks the tools the demos need and downloads the engine CLIs into chapter15/.bin.
# Nothing is installed system-wide.
#   00-lab/tools.sh                     download what is missing or not at the pinned version
#   00-lab/tools.sh --update-checksums  maintainers: refresh 00-lab/checksums.txt after a version bump
#
# Versions are pinned in versions.env. Every download is checked against a SHA-256 before it is used:
# the release's own checksums file where the project publishes one (flux, argocd, flux-operator),
# otherwise the value pinned in 00-lab/checksums.txt (kargo, sveltosctl).
# .bin/.versions records which version each binary has; after a version bump the old one is replaced.
source "$(dirname "$0")/lib.sh"
source "$LAB_DIR/cli-pins.sh"

os=$(uname -s | tr '[:upper:]' '[:lower:]')
arch=$(uname -m); [[ $arch == x86_64 ]] && arch=amd64; [[ $arch == aarch64 ]] && arch=arm64
BIN="$CH15_DIR/.bin"; mkdir -p "$BIN"
PINS="$LAB_DIR/checksums.txt"

# Release data for a CLI: <repo> <tag> <asset> <checksums asset or "-"> <tar member or "-">
release() { # <name> <version> [os] [arch]
  local v=$2 o=${3:-$os} a=${4:-$arch}
  case $1 in
    flux)              echo "fluxcd/flux2 v$v flux_${v}_${o}_${a}.tar.gz flux_${v}_checksums.txt flux" ;;
    argocd)            echo "argoproj/argo-cd $v argocd-${o}-${a} cli_checksums.txt -" ;;
    kargo)             echo "akuity/kargo v$v kargo-${o}-${a} - -" ;;
    sveltosctl)        echo "projectsveltos/sveltosctl $v sveltosctl-${o}-${a} - -" ;;
    flux-operator-mcp) echo "controlplaneio-fluxcd/flux-operator v$v flux-operator-mcp_${v}_${o}_${a}.tar.gz flux-operator_${v}_checksums.txt flux-operator-mcp" ;;
  esac
}

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{print $1}'; }

if [[ "${1:-}" == "--update-checksums" ]]; then
  say "Pinning SHA-256 values for CLIs without a published checksums file (from the GitHub release API)"
  need jq
  { echo "# SHA-256 of engine CLI downloads whose releases publish no checksums file."
    echo "# Written by: 00-lab/tools.sh --update-checksums (values from the GitHub release asset digests)."
    echo "# Format: <sha256>  <repo>@<tag>/<asset>"
    cli_pins | while read -r name ver; do
      read -r repo tag _ sums _ <<<"$(release "$name" "$ver")"
      [[ "$sums" == "-" ]] || continue
      curl -fsSL "https://api.github.com/repos/$repo/releases/tags/$tag" |
        jq -r --arg p "$repo@$tag/" '.assets[] | select(.name|test("-(darwin|linux)-(amd64|arm64)$")) | "\(.digest|sub("^sha256:";""))  \($p)\(.name)"'
    done; } > "$PINS.tmp"
  mv "$PINS.tmp" "$PINS"; info "wrote $PINS"; cat "$PINS" | grep -v '^#' | sed 's/^/    /'
  exit 0
fi

say "Required base tools"
for t in docker kind kubectl helm git curl jq yq; do
  if command -v "$t" >/dev/null; then info "ok       $t"; else info "MISSING  $t  (install it first)"; missing=1; fi
done
[[ -z "${missing:-}" ]] || exit 1

expected_sha() { # <repo> <tag> <asset> <checksums asset>
  if [[ "$4" != "-" ]]; then
    curl -fsSL "https://github.com/$1/releases/download/$2/$4" | awk -v f="$3" '$2 == f || $2 == "*"f { print $1 }'
  else
    awk -v k="$1@$2/$3" '$2 == k { print $1 }' "$PINS" 2>/dev/null
  fi
}

fetch() { # <name> <version>
  local name=$1 ver=$2 have repo tag asset sums member want got tmp
  have=$(cli_installed "$BIN" "$name")
  if [[ -x "$BIN/$name" && "$have" == "$ver" ]]; then info "ok       $name $ver"; return; fi
  read -r repo tag asset sums member <<<"$(release "$name" "$ver")"
  if [[ -x "$BIN/$name" ]]; then info "update   $name ${have:-unknown} -> $ver"; else info "download $name $ver"; fi
  want=$(expected_sha "$repo" "$tag" "$asset" "$sums")
  [[ -n "$want" ]] || { echo "no SHA-256 known for $repo@$tag/$asset (run: 00-lab/tools.sh --update-checksums)"; exit 1; }
  tmp=$(mktemp -d "$BIN/.dl.XXXXXX")
  curl -fsSL -o "$tmp/$asset" "https://github.com/$repo/releases/download/$tag/$asset"
  got=$(sha256 "$tmp/$asset")
  if [[ "$got" != "$want" ]]; then rm -rf "$tmp"; echo "checksum mismatch for $asset: expected $want, got $got"; exit 1; fi
  if [[ "$member" != "-" ]]; then tar -xzf "$tmp/$asset" -C "$tmp" "$member"; mv "$tmp/$member" "$BIN/$name"
  else mv "$tmp/$asset" "$BIN/$name"; fi
  rm -rf "$tmp"; chmod +x "$BIN/$name"
  { [[ -f "$BIN/.versions" ]] && awk -v n="$name" '$1 != n' "$BIN/.versions"; echo "$name $ver"; } > "$BIN/.versions.tmp"
  mv "$BIN/.versions.tmp" "$BIN/.versions"
  info "ok       $name $ver (sha256 verified)"
}

say "Engine CLIs (into $BIN, pinned in versions.env)"
while read -r name ver; do fetch "$name" "$ver"; done < <(cli_pins)

say "Versions"
flux version --client 2>/dev/null | head -1
argocd version --client --short 2>/dev/null | head -1
kargo version --client 2>/dev/null | head -1 || true
sveltosctl version 2>/dev/null | head -1 || true
