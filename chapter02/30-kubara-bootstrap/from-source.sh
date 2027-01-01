#!/usr/bin/env bash
# Alternative setup B for example 30 (see README.md, "If the kubara steps fail"):
# build kubara from the upstream source at the tested tag and keep the catalogs on disk,
# so `kubara init` and `kubara generate` run without a registry.
#   1. git clone --depth 1 --branch v$KUBARA_VERSION https://github.com/kubara-io/kubara .work/kubara-src
#   2. go build -> .work/bin/kubara
#   3. kubara catalog pull + unpackage of the two catalogs from versions.env -> .work/catalogs/
# Needs git and Go (the go.mod of v0.19.0 asks for Go 1.27.3+). No cluster needed.
# The first build downloads Go modules (about 15 s on a fast machine). Idempotent.
#   ./from-source.sh          build and pull, then print how to use it
#   ./from-source.sh delete   remove .work/kubara-src, .work/bin/kubara, .work/catalogs
source "$(cd "$(dirname "$0")/.." && pwd)/00-lab/lib.sh"
SRC="$WORK_DIR/kubara-src"
BIN="$WORK_DIR/bin/kubara"
CATS="$WORK_DIR/catalogs"
TAG="v$KUBARA_VERSION"

if [[ "${1:-}" == "delete" ]]; then
  rm -rf "$SRC" "$BIN" "$CATS"; ok "removed .work/kubara-src, .work/bin/kubara, .work/catalogs"; exit 0
fi
need git go

say "1. git clone --depth 1 --branch $TAG https://github.com/kubara-io/kubara"
if [[ "$(git -C "$SRC" describe --tags --exact-match 2>/dev/null || true)" != "$TAG" ]]; then
  rm -rf "$SRC"
  git -c advice.detachedHead=false clone -q --depth 1 --branch "$TAG" https://github.com/kubara-io/kubara "$SRC"
fi
info "$(git -C "$SRC" log -1 --format='%h %cs %s')"

say "2. go build (the Go module is in src/ of the repository)"
mkdir -p "$WORK_DIR/bin"
(cd "$SRC/src" && CGO_ENABLED=0 go build -ldflags "-X main.version=$TAG" -o "$BIN" .)
info "$("$BIN" --version)"

say "3. kubara catalog pull + unpackage (the only step that needs the registry)"
pull() { # <oci ref> <dir>
  "$BIN" catalog pull "$1" >/dev/null
  rm -rf "$2"
  "$BIN" catalog unpackage "$1" "$2" >/dev/null
  info "$1 -> ${2#"$CH02_DIR"/}"
}
pull "$KUBARA_GENERAL_CATALOG_REF" "$CATS/general"
pull "$KUBARA_BOOTSTRAP_CATALOG_REF" "$CATS/bootstrap"

ok "kubara $TAG built from source; catalogs in .work/catalogs"
info "use both for example 30 (start again from an empty platform repository):"
info "  30-kubara-bootstrap/run.sh delete"
info "  KUBARA_BIN=$BIN KUBARA_GENERAL_CATALOG=$CATS/general KUBARA_BOOTSTRAP_CATALOG=$CATS/bootstrap 30-kubara-bootstrap/run.sh"
