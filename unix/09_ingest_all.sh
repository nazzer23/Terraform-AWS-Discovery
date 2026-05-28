#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR/.." || exit 1
# ============================================================
#  09_ingest_all.sh  -  Run the full ingestion pipeline,
#                         optionally across multiple profiles.
#
#  Usage:
#    ./09_ingest_all.sh                         <- prompts for profile(s)
#    ./09_ingest_all.sh prod                    <- single profile
#    ./09_ingest_all.sh prod staging dev        <- multiple profiles
#    AWS_PROFILES="prod,staging,dev" ./09_ingest_all.sh
# ============================================================
set -uo pipefail

TOTAL=0
PASSED=0
FAILED=0
FAILED_LIST=()

# --- Resolve profile list ---------------------------------------------------
if [ $# -gt 0 ]; then
    PROFILES=("$@")
elif [ -n "${AWS_PROFILES:-}" ]; then
    IFS=',' read -ra PROFILES <<< "$AWS_PROFILES"
else
    read -rp "Enter AWS profile(s) space-separated (leave blank for 'default'): " input
    if [ -z "$input" ]; then
        PROFILES=("default")
    else
        read -ra PROFILES <<< "$input"
    fi
fi

# --- Resolve region (once for all profiles) ---------------------------------
if [ -z "${AWS_DEFAULT_REGION:-}" ]; then
    read -rp "Enter AWS region (leave blank for 'us-east-1'): " region_input
    export AWS_DEFAULT_REGION="${region_input:-us-east-1}"
fi

echo "[INFO] Region  : $AWS_DEFAULT_REGION"
echo "[INFO] Profiles: ${PROFILES[*]}"

TOTAL=${#PROFILES[@]}

# --- Run pipeline for each profile ------------------------------------------
run_profile() {
    local profile="$1"
    export AWS_PROFILE="$profile"

    echo
    echo "============================================================"
    echo "  [$profile] Starting ingestion  (Region: $AWS_DEFAULT_REGION)"
    echo "============================================================"

    local scripts=(
        "$SCRIPT_DIR/00_setup.sh"
        "$SCRIPT_DIR/01_ingest_vpc.sh"
        "$SCRIPT_DIR/02_ingest_ec2.sh"
        "$SCRIPT_DIR/03_ingest_s3.sh"
        "$SCRIPT_DIR/04_ingest_iam.sh"
        "$SCRIPT_DIR/05_ingest_rds.sh"
        "$SCRIPT_DIR/06_ingest_lambda.sh"
        "$SCRIPT_DIR/07_ingest_sg.sh"
        "$SCRIPT_DIR/10_ingest_eks.sh"
        "$SCRIPT_DIR/11_ingest_cloudfront.sh"
        "$SCRIPT_DIR/12_ingest_route53.sh"
        "$SCRIPT_DIR/13_ingest_messaging.sh"
        "$SCRIPT_DIR/14_ingest_secrets.sh"
        "$SCRIPT_DIR/15_ingest_kms.sh"
        "$SCRIPT_DIR/16_ingest_backup.sh"
        "$SCRIPT_DIR/18_ingest_acm.sh"
        "$SCRIPT_DIR/19_ingest_waf.sh"
        "$SCRIPT_DIR/20_ingest_elasticache.sh"
        "$SCRIPT_DIR/21_ingest_cloudwatch.sh"
        "$SCRIPT_DIR/08_generate_imports.sh"
    )

    for script in "${scripts[@]}"; do
        if ! bash "$script"; then
            echo "[$profile] FAILED at $script"
            return 1
        fi
    done

    echo
    echo "[$profile] Done."
    echo "  Raw data : imported/$profile/$AWS_DEFAULT_REGION/"
    echo "  TF files : generated/$profile/$AWS_DEFAULT_REGION/"
    return 0
}

for profile in "${PROFILES[@]}"; do
    if run_profile "$profile"; then
        PASSED=$((PASSED + 1))
    else
        FAILED=$((FAILED + 1))
        FAILED_LIST+=("$profile")
    fi
done

# --- Summary ----------------------------------------------------------------
echo
echo "============================================================"
echo "  Ingestion summary"
echo "  Region  : $AWS_DEFAULT_REGION"
echo "  Total   : $TOTAL"
echo "  Passed  : $PASSED"
echo "  Failed  : $FAILED"
if [ ${#FAILED_LIST[@]} -gt 0 ]; then
    echo "  Failed  : ${FAILED_LIST[*]}"
fi
echo "============================================================"

# --- Reconciliation report (runs regardless of partial failures) ------------
echo
echo "[RPT] Generating reconciliation report..."
bash "$SCRIPT_DIR/17_generate_report.sh"
echo "[RPT] Report: report/report.html"

[ $FAILED -gt 0 ] && exit 1 || exit 0
