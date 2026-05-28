#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  11_ingest_cloudfront.sh  -  Ingest CloudFront Distributions,
#                                Origin Access Identities,
#                                Cache Policies, Functions
#  Note: CloudFront is a global service - region is not used.
# ============================================================
set -euo pipefail

AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/cloudfront"

echo "[CF] Profile: $AWS_PROFILE"

echo "[CF] Fetching distributions list..."
aws cloudfront list-distributions $PROF --output json > "$OUT/distributions_list.json"
echo "[CF] Saved: $OUT/distributions_list.json"

echo "[CF] Fetching per-distribution full config..."
python3 -c "
import json, sys
data = json.load(open('$OUT/distributions_list.json'))
items = data.get('DistributionList', {}).get('Items', [])
[print(d['Id']) for d in items]
" | while IFS= read -r DIST; do
    echo "  [CF] Distribution: $DIST"
    aws cloudfront get-distribution        $PROF --id "$DIST" --output json > "$OUT/dist_${DIST}_detail.json" 2>/dev/null || true
    aws cloudfront get-distribution-config $PROF --id "$DIST" --output json > "$OUT/dist_${DIST}_config.json" 2>/dev/null || true
done

echo "[CF] Fetching Origin Access Identities..."
aws cloudfront list-cloud-front-origin-access-identities $PROF --output json > "$OUT/origin_access_identities.json" 2>/dev/null || true
echo "[CF] Saved: $OUT/origin_access_identities.json"

echo "[CF] Fetching Cache Policies..."
aws cloudfront list-cache-policies $PROF --type custom --output json > "$OUT/cache_policies.json" 2>/dev/null || true
echo "[CF] Saved: $OUT/cache_policies.json"

echo "[CF] Fetching CloudFront Functions..."
aws cloudfront list-functions $PROF --output json > "$OUT/functions.json" 2>/dev/null || true
echo "[CF] Saved: $OUT/functions.json"

echo
echo "[CF] Done. Review files in $OUT/"
