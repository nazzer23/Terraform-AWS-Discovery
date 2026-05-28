#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  06_ingest_lambda.sh  -  Ingest Lambda Functions, Layers,
#                            Event Source Mappings, Aliases
# ============================================================
set -euo pipefail

AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/lambda"

echo "[LAMBDA] Profile: $AWS_PROFILE"

echo "[LAMBDA] Fetching Functions..."
aws lambda list-functions $PROF \
    --query "Functions[*].{name:FunctionName,arn:FunctionArn,runtime:Runtime,role:Role,handler:Handler,memory:MemorySize,timeout:Timeout,lastModified:LastModified}" \
    --output json > "$OUT/functions.json"
echo "[LAMBDA] Saved: $OUT/functions.json"

echo "[LAMBDA] Fetching per-function details..."
aws lambda list-functions $PROF --output json \
    | python3 -c "import json,sys; [print(f['FunctionName']) for f in json.load(sys.stdin)['Functions']]" \
    | while IFS= read -r FN; do
        echo "  [LAMBDA] Function: $FN"
        aws lambda get-function-configuration         $PROF --function-name "$FN" --output json > "$OUT/fn_${FN}_config.json" 2>/dev/null || true
        aws lambda list-function-event-invoke-configs $PROF --function-name "$FN" --output json > "$OUT/fn_${FN}_invoke_config.json" 2>/dev/null || true
        aws lambda list-event-source-mappings         $PROF --function-name "$FN" --output json > "$OUT/fn_${FN}_esm.json" 2>/dev/null || true
        aws lambda list-aliases                       $PROF --function-name "$FN" --output json > "$OUT/fn_${FN}_aliases.json" 2>/dev/null || true
        aws lambda get-function-concurrency           $PROF --function-name "$FN" --output json > "$OUT/fn_${FN}_concurrency.json" 2>/dev/null || true
        aws lambda get-policy                         $PROF --function-name "$FN" --output json > "$OUT/fn_${FN}_policy.json" 2>/dev/null || true
    done

echo "[LAMBDA] Fetching Layers..."
aws lambda list-layers $PROF \
    --query "Layers[*].{name:LayerName,arn:LayerArn,latestVersion:LatestMatchingVersion.LayerVersionArn,runtime:LatestMatchingVersion.CompatibleRuntimes}" \
    --output json > "$OUT/layers.json"
echo "[LAMBDA] Saved: $OUT/layers.json"

echo
echo "[LAMBDA] Done. Review files in $OUT/"
