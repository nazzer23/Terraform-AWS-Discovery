#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  18_ingest_acm.sh  -  Ingest ACM Certificates
# ============================================================
set -euo pipefail

AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/acm"

echo "[ACM] Profile: $AWS_PROFILE"

echo "[ACM] Fetching certificate list..."
aws acm list-certificates $PROF \
    --query "CertificateSummaryList[*].{arn:CertificateArn,domain:DomainName,status:Status}" \
    --output json > "$OUT/certificates.json"
echo "[ACM] Saved: $OUT/certificates.json"

echo "[ACM] Fetching certificate details (per certificate)..."
python3 -c "import json,sys; [print(c['arn']+'|'+c['arn'].split('/')[-1]) for c in json.load(open(sys.argv[1])) if c.get('arn')]" "$OUT/certificates.json" \
    | while IFS='|' read -r CERT_ARN CERT_ID; do
        echo "  [ACM] Certificate: $CERT_ID"
        aws acm describe-certificate $PROF --certificate-arn "$CERT_ARN" \
            --output json > "$OUT/cert_${CERT_ID}_detail.json" 2>/dev/null || true
    done

echo
echo "[ACM] Done. Review files in $OUT/"
