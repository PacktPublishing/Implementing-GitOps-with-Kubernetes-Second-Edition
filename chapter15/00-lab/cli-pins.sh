# The engine CLIs that 00-lab/tools.sh downloads into chapter15/.bin, and the version each one is pinned to.
# Source it, do not run it. Used by tools.sh and doctor.sh. Versions come from versions.env.
# shellcheck shell=bash
# shellcheck source=versions.env
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/versions.env"

# One line per CLI: <name> <pinned version>
cli_pins() {
  echo "flux ${FLUX_CLI_VERSION}"
  echo "argocd ${ARGOCD_CLI_VERSION}"
  echo "kargo ${KARGO_VERSION}"
  echo "sveltosctl ${SVELTOSCTL_VERSION}"
  echo "flux-operator-mcp ${FLUX_OPERATOR_VERSION}"
}

# Version recorded in .bin/.versions for a CLI, empty if none. Usage: cli_installed <bin dir> <name>
cli_installed() { [[ -f "$1/.versions" ]] && awk -v n="$2" '$1 == n { print $2 }' "$1/.versions" || true; }
