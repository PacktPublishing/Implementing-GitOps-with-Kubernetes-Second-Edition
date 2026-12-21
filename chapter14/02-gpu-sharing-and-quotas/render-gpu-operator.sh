#!/usr/bin/env bash
# Renders the real NVIDIA GPU Operator catalog entry locally (no cluster needed),
# so you can see what a GPU spoke would receive for each sharing mode.
#   ./render-gpu-operator.sh [time-slicing|mig|exclusive] [--dry-run]
# With --dry-run, the complete output also goes to .work/manifests/02-gpu-sharing-and-quotas/.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"
HERE="$(cd "$(dirname "$0")" && pwd)"
MODE="${1:-time-slicing}"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

cp -R "$HERE/catalog/platform-components/helm/gpu-operator" "$TMP/gpu-operator"
mkdir -p "$TMP/template-library/templates"
cat > "$TMP/template-library/Chart.yaml" <<'EOT'
apiVersion: v2
name: template-library
type: library
version: 0.5.0
EOT
cat > "$TMP/template-library/templates/_ns.tpl" <<'EOT'
{{- define "templateLibrary.k8s.namespace" -}}
apiVersion: v1
kind: Namespace
metadata:
  name: {{ .Release.Namespace }}
{{- end -}}
EOT
helm dependency build "$TMP/gpu-operator" >/dev/null
cat > "$TMP/values.yaml" <<EOT
sharingMode: $MODE
replicas: 4
gpu-operator:
  devicePlugin:
    config:
      name: time-slicing-config
      default: any
EOT
[[ "$MODE" == "time-slicing" ]] || printf 'sharingMode: %s\n' "$MODE" > "$TMP/values.yaml"
if dry_run && [[ "${CH14_NO_EXPORT:-0}" != "1" ]]; then
  out="$CH14_MANIFESTS/$CH14_STEP"; mkdir -p "$out"
  { printf '# GPU Operator for a GPU spoke, sharingMode=%s. Rendered locally, not applied.\n' "$MODE"
    helm template gpu-operator "$TMP/gpu-operator" -n gpu-operator -f "$TMP/values.yaml"; } > "$out/gpu-operator.yaml"
  ok "manifests: ${out#"$CH14_ROOT"/}/gpu-operator.yaml"
fi
log "GPU Operator objects for sharingMode=$MODE"
helm template gpu-operator "$TMP/gpu-operator" -n gpu-operator -f "$TMP/values.yaml" \
  | yq -N 'select(.kind != null) | .kind + "/" + .metadata.name' | sort | uniq | head -40
if [[ "$MODE" == "time-slicing" ]]; then
  echo; log "the time-slicing ConfigMap the device plugin reads:"
  helm template gpu-operator "$TMP/gpu-operator" -n gpu-operator -f "$TMP/values.yaml" \
    | yq 'select(.kind == "ConfigMap" and .metadata.name == "time-slicing-config")'
fi
