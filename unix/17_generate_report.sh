#!/usr/bin/env bash
# ============================================================
#  17_generate_report.sh  -  Generate HTML + CSV reconciliation
#                               report from all imported profiles.
#
#  Usage:
#    ./unix/17_generate_report.sh               <- all profiles under imported/
#    ./unix/17_generate_report.sh prod staging  <- specific profiles only
# ============================================================
cd "$(dirname "$0")/.." || exit 1
set -euo pipefail

echo "[RPT] Generating reconciliation report..."
python3 generate_report.py "$@"
echo "[RPT] Open report/report.html in a browser to review."
