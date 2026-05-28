#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  10_ingest_eks.sh  -  Ingest EKS Clusters, Node Groups,
#                         Fargate Profiles, Add-ons
# ============================================================
set -euo pipefail

AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/eks"

echo "[EKS] Profile: $AWS_PROFILE"

echo "[EKS] Fetching cluster list..."
aws eks list-clusters $PROF --output json \
    | python3 -c "import json,sys; [print(c) for c in json.load(sys.stdin).get('clusters',[])]" \
    | while IFS= read -r CLUSTER; do
        echo "  [EKS] Cluster: $CLUSTER"
        aws eks describe-cluster $PROF --name "$CLUSTER" --output json > "$OUT/cluster_${CLUSTER}_detail.json" 2>/dev/null || true

        # Node groups
        aws eks list-nodegroups $PROF --cluster-name "$CLUSTER" --output json 2>/dev/null \
            | python3 -c "import json,sys; [print(n) for n in json.load(sys.stdin).get('nodegroups',[])]" \
            | while IFS= read -r NG; do
                echo "    [EKS] Node group: $NG"
                aws eks describe-nodegroup $PROF --cluster-name "$CLUSTER" --nodegroup-name "$NG" \
                    --output json > "$OUT/nodegroup_${CLUSTER}_${NG}_detail.json" 2>/dev/null || true
            done

        # Fargate profiles
        aws eks list-fargate-profiles $PROF --cluster-name "$CLUSTER" --output json 2>/dev/null \
            | python3 -c "import json,sys; [print(p) for p in json.load(sys.stdin).get('fargateProfileNames',[])]" \
            | while IFS= read -r FP; do
                aws eks describe-fargate-profile $PROF --cluster-name "$CLUSTER" --fargate-profile-name "$FP" \
                    --output json > "$OUT/fargate_${CLUSTER}_${FP}_detail.json" 2>/dev/null || true
            done

        # Add-ons
        aws eks list-addons $PROF --cluster-name "$CLUSTER" --output json 2>/dev/null \
            | python3 -c "import json,sys; [print(a) for a in json.load(sys.stdin).get('addons',[])]" \
            | while IFS= read -r ADDON; do
                aws eks describe-addon $PROF --cluster-name "$CLUSTER" --addon-name "$ADDON" \
                    --output json > "$OUT/addon_${CLUSTER}_${ADDON}_detail.json" 2>/dev/null || true
            done
    done

echo
echo "[EKS] Done. Review files in $OUT/"
