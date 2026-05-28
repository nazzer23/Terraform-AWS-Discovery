#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  21_ingest_cloudwatch.sh  -  Ingest CloudWatch metric alarms
#                               and CloudWatch Logs log groups
# ============================================================
set -euo pipefail

AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/cloudwatch"

echo "[CW] Profile: $AWS_PROFILE"

echo "[CW] Fetching CloudWatch metric alarms..."
aws cloudwatch describe-alarms $PROF --alarm-types MetricAlarm \
    --query "MetricAlarms[*].{name:AlarmName,description:AlarmDescription,metric:MetricName,namespace:Namespace,statistic:Statistic,period:Period,threshold:Threshold,comparison:ComparisonOperator,evaluation_periods:EvaluationPeriods,actions_enabled:ActionsEnabled,alarm_actions:AlarmActions,ok_actions:OKActions,dimensions:Dimensions}" \
    --output json > "$OUT/alarms.json"
echo "[CW] Saved: $OUT/alarms.json"

echo "[CW] Fetching CloudWatch Logs log groups..."
aws logs describe-log-groups $PROF \
    --query "logGroups[*].{name:logGroupName,retention:retentionInDays,kms_key:kmsKeyId}" \
    --output json > "$OUT/log_groups.json"
echo "[CW] Saved: $OUT/log_groups.json"

echo
echo "[CW] Done. Review files in $OUT/"
