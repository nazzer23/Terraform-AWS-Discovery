#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  14_ingest_secrets.sh  -  Ingest Secrets Manager (metadata
#                              only, NO secret values) and
#                              SSM Parameter Store (metadata only)
# ============================================================
set -euo pipefail

AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/secrets"

echo "[SEC] Profile: $AWS_PROFILE"

# -- Secrets Manager (metadata ONLY - values are never fetched) ---------------
echo "[SEC] Fetching Secrets Manager secrets (metadata only)..."
aws secretsmanager list-secrets $PROF --output json > "$OUT/secrets_manager.json"
echo "[SEC] Saved: $OUT/secrets_manager.json"

python3 -c "
import json, sys
data = json.load(open('$OUT/secrets_manager.json'))
[print(s['ARN'] + '|' + s['Name']) for s in data.get('SecretList', [])]
" | while IFS='|' read -r SARN SNAME; do
    echo "  [SEC] Secret: $SNAME"
    aws secretsmanager describe-secret      $PROF --secret-id "$SARN" --output json > "$OUT/sm_${SNAME}_detail.json" 2>/dev/null || true
    aws secretsmanager get-resource-policy  $PROF --secret-id "$SARN" --output json > "$OUT/sm_${SNAME}_policy.json" 2>/dev/null || true
done

# -- SSM Parameter Store (metadata ONLY - values are never fetched) -----------
echo "[SSM] Fetching Parameter Store parameters (metadata only)..."
aws ssm describe-parameters $PROF --output json > "$OUT/ssm_parameters.json"
echo "[SSM] Saved: $OUT/ssm_parameters.json"

echo
echo "[SEC] Done. Review files in $OUT/"
echo "[SEC] NOTE: Secret values and parameter values were intentionally NOT fetched."
