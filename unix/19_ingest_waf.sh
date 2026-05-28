#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  19_ingest_waf.sh  -  Ingest WAFv2 Web ACLs and IP Sets
#
#  NOTE: CloudFront-scoped WAF is a global resource that must
#        be queried from us-east-1 regardless of the active
#        region. The CLOUDFRONT scope query always targets
#        us-east-1; the REGIONAL scope uses AWS_DEFAULT_REGION.
# ============================================================
set -euo pipefail

AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/waf"

echo "[WAF] Profile: $AWS_PROFILE"

# -- Regional Web ACLs --------------------------------------------------------
echo "[WAF] Fetching regional Web ACLs..."
aws wafv2 list-web-acls $PROF --scope REGIONAL \
    --query "WebACLs[*].{name:Name,id:Id,arn:ARN,description:Description}" \
    --output json > "$OUT/web_acls_regional.json"
echo "[WAF] Saved: $OUT/web_acls_regional.json"

echo "[WAF] Fetching regional Web ACL details..."
python3 -c "import json,sys; [print(a['name']+'|'+a['id']) for a in json.load(open(sys.argv[1])) if a.get('id')]" "$OUT/web_acls_regional.json" \
    | while IFS='|' read -r ACL_NAME ACL_ID; do
        echo "  [WAF] ACL: $ACL_NAME"
        aws wafv2 get-web-acl $PROF --name "$ACL_NAME" --scope REGIONAL --id "$ACL_ID" \
            --output json > "$OUT/acl_${ACL_ID}_regional_detail.json" 2>/dev/null || true
    done

# -- CloudFront Web ACLs (always us-east-1) -----------------------------------
echo "[WAF] Fetching CloudFront Web ACLs (us-east-1)..."
aws wafv2 list-web-acls $PROF --scope CLOUDFRONT --region us-east-1 \
    --query "WebACLs[*].{name:Name,id:Id,arn:ARN,description:Description}" \
    --output json > "$OUT/web_acls_cloudfront.json" 2>/dev/null || true
echo "[WAF] Saved: $OUT/web_acls_cloudfront.json"

if [ -s "$OUT/web_acls_cloudfront.json" ]; then
    python3 -c "import json,sys; [print(a['name']+'|'+a['id']) for a in json.load(open(sys.argv[1])) if a.get('id')]" "$OUT/web_acls_cloudfront.json" \
        | while IFS='|' read -r ACL_NAME ACL_ID; do
            echo "  [WAF] CloudFront ACL: $ACL_NAME"
            aws wafv2 get-web-acl $PROF --name "$ACL_NAME" --scope CLOUDFRONT --id "$ACL_ID" --region us-east-1 \
                --output json > "$OUT/acl_${ACL_ID}_cloudfront_detail.json" 2>/dev/null || true
        done
fi

# -- Regional IP Sets ---------------------------------------------------------
echo "[WAF] Fetching regional IP sets..."
aws wafv2 list-ip-sets $PROF --scope REGIONAL \
    --query "IPSets[*].{name:Name,id:Id,arn:ARN,description:Description}" \
    --output json > "$OUT/ip_sets_regional.json"
echo "[WAF] Saved: $OUT/ip_sets_regional.json"

echo "[WAF] Fetching regional IP set details..."
python3 -c "import json,sys; [print(s['name']+'|'+s['id']) for s in json.load(open(sys.argv[1])) if s.get('id')]" "$OUT/ip_sets_regional.json" \
    | while IFS='|' read -r SET_NAME SET_ID; do
        echo "  [WAF] IP set: $SET_NAME"
        aws wafv2 get-ip-set $PROF --name "$SET_NAME" --scope REGIONAL --id "$SET_ID" \
            --output json > "$OUT/ipset_${SET_ID}_regional_detail.json" 2>/dev/null || true
    done

echo
echo "[WAF] Done. Review files in $OUT/"
