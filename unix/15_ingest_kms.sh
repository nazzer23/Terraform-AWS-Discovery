#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  15_ingest_kms.sh  -  Ingest KMS customer-managed keys,
#                          aliases and key policies
# ============================================================
set -euo pipefail

AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/kms"

echo "[KMS] Profile: $AWS_PROFILE"

echo "[KMS] Fetching KMS key list..."
aws kms list-keys $PROF --output json \
    | python3 -c "import json,sys; [print(k['KeyId']) for k in json.load(sys.stdin).get('Keys',[])]" \
    | while IFS= read -r KID; do
        # Describe key to determine if it's customer-managed and enabled
        TMP=$(mktemp)
        aws kms describe-key $PROF --key-id "$KID" --output json > "$TMP" 2>/dev/null || { rm -f "$TMP"; continue; }
        ACTION=$(python3 -c "
import json, sys
d = json.load(open('$TMP'))
m = d.get('KeyMetadata', {})
print('keep') if m.get('KeyManager') == 'CUSTOMER' and m.get('KeyState') == 'Enabled' else print('skip')
")
        if [ "$ACTION" = "keep" ]; then
            echo "  [KMS] Key: $KID"
            cp "$TMP" "$OUT/key_${KID}_detail.json"
            aws kms get-key-policy     $PROF --key-id "$KID" --policy-name default --output json > "$OUT/key_${KID}_policy.json" 2>/dev/null || true
            aws kms list-aliases       $PROF --key-id "$KID" --output json > "$OUT/key_${KID}_aliases.json" 2>/dev/null || true
            aws kms list-resource-tags $PROF --key-id "$KID" --output json > "$OUT/key_${KID}_tags.json" 2>/dev/null || true
        fi
        rm -f "$TMP"
    done

echo
echo "[KMS] Done. Review files in $OUT/"
