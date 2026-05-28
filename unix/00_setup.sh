#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  00_setup.sh  -  Pre-flight checks and directory scaffolding
# ============================================================
set -euo pipefail

AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"

echo "[SETUP] Profile : $AWS_PROFILE"
echo "[SETUP] Region  : $AWS_DEFAULT_REGION"

# Verify prerequisites
for cmd in aws python3 terraform; do
    if ! command -v "$cmd" &>/dev/null; then
        echo "[SETUP] ERROR: '$cmd' not found. Please install it and re-run."
        exit 1
    fi
done
echo "[SETUP] Prerequisites OK."

# Verify AWS connectivity
if ! aws sts get-caller-identity --profile "$AWS_PROFILE" --output json &>/dev/null; then
    echo "[SETUP] ERROR: Cannot authenticate with profile '$AWS_PROFILE'."
    echo "        Run: aws configure --profile $AWS_PROFILE"
    exit 1
fi
echo "[SETUP] AWS credentials OK."

BASE="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION"

# Wipe and recreate profile+region-scoped directories
if [ -d "$BASE" ]; then
    echo "[SETUP] Removing existing data at $BASE ..."
    rm -rf "$BASE"
fi

for dir in vpc ec2 s3 iam rds lambda sg eks cloudfront route53 messaging secrets kms backup acm waf elasticache cloudwatch; do
    mkdir -p "$BASE/$dir"
done

GEN="generated/$AWS_PROFILE/$AWS_DEFAULT_REGION"
if [ -d "$GEN" ]; then
    echo "[SETUP] Removing existing generated files at $GEN ..."
    rm -rf "$GEN"
fi
mkdir -p "$GEN"

echo "[SETUP] Directories created under $BASE/"
echo
echo "[SETUP] Done."
