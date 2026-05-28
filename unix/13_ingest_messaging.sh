#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  13_ingest_messaging.sh  -  Ingest SNS Topics,
#                               SQS Queues and their configs
# ============================================================
set -euo pipefail

AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/messaging"

echo "[MSG] Profile: $AWS_PROFILE"

# -- SNS -----------------------------------------------------------------------
echo "[SNS] Fetching topics..."
aws sns list-topics $PROF --output json > "$OUT/sns_topics.json"
echo "[SNS] Saved: $OUT/sns_topics.json"

python3 -c "
import json, sys
data = json.load(open('$OUT/sns_topics.json'))
[print(t['TopicArn']) for t in data.get('Topics', [])]
" | while IFS= read -r TOPIC; do
    TNAME="${TOPIC##*:}"
    echo "  [SNS] Topic: $TOPIC"
    aws sns get-topic-attributes          $PROF --topic-arn "$TOPIC" --output json > "$OUT/sns_${TNAME}_attrs.json" 2>/dev/null || true
    aws sns list-subscriptions-by-topic   $PROF --topic-arn "$TOPIC" --output json > "$OUT/sns_${TNAME}_subscriptions.json" 2>/dev/null || true
    aws sns list-tags-for-resource        $PROF --resource-arn "$TOPIC" --output json > "$OUT/sns_${TNAME}_tags.json" 2>/dev/null || true
done

# -- SQS -----------------------------------------------------------------------
echo "[SQS] Fetching queues..."
aws sqs list-queues $PROF --output json > "$OUT/sqs_queues.json"
echo "[SQS] Saved: $OUT/sqs_queues.json"

python3 -c "
import json, sys
data = json.load(open('$OUT/sqs_queues.json'))
[print(u) for u in data.get('QueueUrls', [])]
" | while IFS= read -r QURL; do
    QNAME="${QURL##*/}"
    echo "  [SQS] Queue: $QNAME"
    aws sqs get-queue-attributes $PROF --queue-url "$QURL" --attribute-names All --output json > "$OUT/sqs_${QNAME}_attrs.json" 2>/dev/null || true
    aws sqs list-queue-tags      $PROF --queue-url "$QURL" --output json > "$OUT/sqs_${QNAME}_tags.json" 2>/dev/null || true
done

echo
echo "[MSG] Done. Review files in $OUT/"
