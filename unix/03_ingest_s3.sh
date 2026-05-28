#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  03_ingest_s3.sh  -  Ingest S3 Buckets with config details
# ============================================================
set -euo pipefail

AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/s3"

echo "[S3] Profile: $AWS_PROFILE"

echo "[S3] Fetching bucket list..."
aws s3api list-buckets $PROF \
    --query "Buckets[*].{name:Name,created:CreationDate}" \
    --output json > "$OUT/buckets.json"
echo "[S3] Saved: $OUT/buckets.json"

echo "[S3] Fetching per-bucket configuration..."
aws s3api list-buckets $PROF --output json \
    | python3 -c "import json,sys; [print(b['Name']) for b in json.load(sys.stdin)['Buckets']]" \
    | while IFS= read -r BUCKET; do
        echo "  [S3] Processing bucket: $BUCKET"
        aws s3api get-bucket-location          $PROF --bucket "$BUCKET" --output json > "$OUT/${BUCKET}_location.json" 2>/dev/null || true
        aws s3api get-bucket-versioning        $PROF --bucket "$BUCKET" --output json > "$OUT/${BUCKET}_versioning.json" 2>/dev/null || true
        aws s3api get-bucket-encryption        $PROF --bucket "$BUCKET" --output json > "$OUT/${BUCKET}_encryption.json" 2>/dev/null || true
        aws s3api get-bucket-logging           $PROF --bucket "$BUCKET" --output json > "$OUT/${BUCKET}_logging.json" 2>/dev/null || true
        aws s3api get-public-access-block      $PROF --bucket "$BUCKET" --output json > "$OUT/${BUCKET}_public_access_block.json" 2>/dev/null || true
        aws s3api get-bucket-policy            $PROF --bucket "$BUCKET" --output json > "$OUT/${BUCKET}_policy.json" 2>/dev/null || true
        aws s3api get-bucket-tagging           $PROF --bucket "$BUCKET" --output json > "$OUT/${BUCKET}_tags.json" 2>/dev/null || true
        aws s3api get-bucket-lifecycle-configuration $PROF --bucket "$BUCKET" --output json > "$OUT/${BUCKET}_lifecycle.json" 2>/dev/null || true
        aws s3api get-bucket-cors              $PROF --bucket "$BUCKET" --output json > "$OUT/${BUCKET}_cors.json" 2>/dev/null || true
        aws s3api get-bucket-website           $PROF --bucket "$BUCKET" --output json > "$OUT/${BUCKET}_website.json" 2>/dev/null || true
    done

echo
echo "[S3] Done. Review files in $OUT/"
