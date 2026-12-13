#!/usr/bin/env bash
# A new model version arrives (a training pipeline or a vendor release). A bot opens a pull
# request against the dev overlay only. Here we play the bot and commit to main directly.
source "$(cd "$(dirname "$0")/.." && pwd)/lib.sh"; require_hub
HERE="$(cd "$(dirname "$0")" && pwd)"
MODEL="${1:-qwen2.5:1.5b}"
DIGEST="${2:-65ec06548149b04c096a120e4a6da9d4017ea809c91734ea5631e89f96ddc57b}"

env="$CH14_PLATFORM_REPO/teams/ml-dev/model.env"
sed -i.bak -e "s|^MODEL=.*|MODEL=$MODEL|" -e "s|^MODEL_DIGEST=.*|MODEL_DIGEST=$DIGEST|" "$env" && rm -f "$env.bak"
commit_and_push "ml-dev: new model $MODEL@${DIGEST:0:12}" --no-generate
refresh_apps
sleep 20
wait_app team-ml-dev 900
"$HERE/status.sh"
