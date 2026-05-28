#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  08_generate_imports.sh  -  Generate Terraform resource files
# ============================================================
set -euo pipefail

AWS_PROFILE="${AWS_PROFILE:-default}"
AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"

echo "[GEN] Profile: $AWS_PROFILE  Region: $AWS_DEFAULT_REGION"
python3 generate_resources.py "$AWS_PROFILE" "$AWS_DEFAULT_REGION"
