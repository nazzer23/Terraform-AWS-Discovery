#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  12_ingest_route53.sh  -  Ingest Route53 Hosted Zones,
#                              Resource Record Sets,
#                              Health Checks, Resolver Rules
#  Note: Route53 is a global service - region is not used.
# ============================================================
set -euo pipefail

AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/route53"

echo "[R53] Profile: $AWS_PROFILE"

echo "[R53] Fetching hosted zones..."
aws route53 list-hosted-zones $PROF --output json > "$OUT/zones.json"
echo "[R53] Saved: $OUT/zones.json"

echo "[R53] Fetching records per zone..."
python3 -c "
import json, sys
data = json.load(open('$OUT/zones.json'))
for z in data['HostedZones']:
    zone_id   = z['Id'].split('/')[-1]
    zone_name = z['Name'].rstrip('.')
    print(zone_id + '|' + zone_name)
" | while IFS='|' read -r ZONE_ID ZONE_NAME; do
    echo "  [R53] Zone: $ZONE_ID ($ZONE_NAME)"
    aws route53 list-resource-record-sets $PROF --hosted-zone-id "$ZONE_ID" \
        --output json > "$OUT/zone_${ZONE_ID}_records.json" 2>/dev/null || true
    aws route53 get-hosted-zone $PROF --id "$ZONE_ID" \
        --output json > "$OUT/zone_${ZONE_ID}_detail.json" 2>/dev/null || true
done

echo "[R53] Fetching health checks..."
aws route53 list-health-checks $PROF --output json > "$OUT/health_checks.json" 2>/dev/null || true
echo "[R53] Saved: $OUT/health_checks.json"

echo "[R53] Fetching Resolver rules..."
aws route53resolver list-resolver-rules $PROF --output json > "$OUT/resolver_rules.json" 2>/dev/null || true
echo "[R53] Saved: $OUT/resolver_rules.json"

echo "[R53] Fetching Resolver endpoints..."
aws route53resolver list-resolver-endpoints $PROF --output json > "$OUT/resolver_endpoints.json" 2>/dev/null || true
echo "[R53] Saved: $OUT/resolver_endpoints.json"

echo
echo "[R53] Done. Review files in $OUT/"
