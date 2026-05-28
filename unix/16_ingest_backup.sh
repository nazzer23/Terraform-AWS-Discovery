#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  16_ingest_backup.sh  -  Ingest AWS Backup vaults, plans,
#                             selections, and EBS DLM lifecycle
#                             policies
# ============================================================
set -euo pipefail

AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/backup"

echo "[BAK] Profile: $AWS_PROFILE"

# -- AWS Backup ---------------------------------------------------------------
echo "[BAK] Fetching backup vaults..."
aws backup list-backup-vaults $PROF --output json > "$OUT/vaults.json"
echo "[BAK] Saved: $OUT/vaults.json"

echo "[BAK] Fetching backup plans..."
aws backup list-backup-plans $PROF --output json > "$OUT/plans.json"
echo "[BAK] Saved: $OUT/plans.json"

python3 -c "
import json, sys
data = json.load(open('$OUT/plans.json'))
[print(p['BackupPlanId'] + '|' + p.get('BackupPlanName', 'unknown')) for p in data.get('BackupPlansList', [])]
" | while IFS='|' read -r PLAN_ID PLAN_NAME; do
    echo "  [BAK] Plan: $PLAN_NAME"
    aws backup get-backup-plan          $PROF --backup-plan-id "$PLAN_ID" --output json > "$OUT/plan_${PLAN_ID}_detail.json" 2>/dev/null || true
    aws backup list-backup-selections   $PROF --backup-plan-id "$PLAN_ID" --output json > "$OUT/plan_${PLAN_ID}_selections.json" 2>/dev/null || true

    # Fetch each selection detail
    aws backup list-backup-selections $PROF --backup-plan-id "$PLAN_ID" --output json 2>/dev/null \
        | python3 -c "
import json, sys
data = json.load(sys.stdin)
[print(s['SelectionId'] + '|' + s.get('SelectionName', 'unknown')) for s in data.get('BackupSelectionsList', [])]
" | while IFS='|' read -r SEL_ID SEL_NAME; do
        aws backup get-backup-selection $PROF --backup-plan-id "$PLAN_ID" --selection-id "$SEL_ID" \
            --output json > "$OUT/plan_${PLAN_ID}_selection_${SEL_ID}_detail.json" 2>/dev/null || true
    done
done

echo "[BAK] Fetching backup jobs (last 100)..."
aws backup list-backup-jobs $PROF --output json > "$OUT/recent_jobs.json" 2>/dev/null || true
echo "[BAK] Saved: $OUT/recent_jobs.json"

# -- EBS DLM Lifecycle Policies -----------------------------------------------
echo "[DLM] Fetching DLM lifecycle policies..."
aws dlm get-lifecycle-policies $PROF --output json > "$OUT/dlm_policies.json" 2>/dev/null || true
echo "[DLM] Saved: $OUT/dlm_policies.json"

python3 -c "
import json, sys
data = json.load(open('$OUT/dlm_policies.json'))
[print(p['PolicyId']) for p in data.get('Policies', [])]
" | while IFS= read -r DLM_ID; do
    echo "  [DLM] Policy: $DLM_ID"
    aws dlm get-lifecycle-policy $PROF --policy-id "$DLM_ID" \
        --output json > "$OUT/dlm_${DLM_ID}_detail.json" 2>/dev/null || true
done

echo
echo "[BAK] Done. Review files in $OUT/"
