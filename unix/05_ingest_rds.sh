#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  05_ingest_rds.sh  -  Ingest RDS Instances, Clusters,
#                        Subnet Groups, Parameter Groups,
#                        Option Groups, Snapshots
# ============================================================
set -euo pipefail

AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/rds"

echo "[RDS] Profile: $AWS_PROFILE"

echo "[RDS] Fetching DB Instances..."
aws rds describe-db-instances $PROF \
    --query "DBInstances[*].{id:DBInstanceIdentifier,class:DBInstanceClass,engine:Engine,engineVersion:EngineVersion,status:DBInstanceStatus,endpoint:Endpoint.Address,port:Endpoint.Port,vpc:DBSubnetGroup.VpcId,multiAZ:MultiAZ,storage:AllocatedStorage,encrypted:StorageEncrypted}" \
    --output json > "$OUT/instances.json"
echo "[RDS] Saved: $OUT/instances.json"

echo "[RDS] Fetching Aurora Clusters..."
aws rds describe-db-clusters $PROF \
    --query "DBClusters[*].{id:DBClusterIdentifier,engine:Engine,engineVersion:EngineVersion,status:Status,endpoint:Endpoint,port:Port,members:DBClusterMembers[*].DBInstanceIdentifier}" \
    --output json > "$OUT/clusters.json"
echo "[RDS] Saved: $OUT/clusters.json"

echo "[RDS] Fetching DB Subnet Groups..."
aws rds describe-db-subnet-groups $PROF \
    --query "DBSubnetGroups[*].{name:DBSubnetGroupName,description:DBSubnetGroupDescription,vpc:VpcId,subnets:Subnets[*].SubnetIdentifier}" \
    --output json > "$OUT/subnet_groups.json"
echo "[RDS] Saved: $OUT/subnet_groups.json"

echo "[RDS] Fetching DB Parameter Groups (custom)..."
aws rds describe-db-parameter-groups $PROF --output json \
    | python3 -c "
import json, sys
data = json.load(sys.stdin)
result = [g for g in data['DBParameterGroups'] if not g['DBParameterGroupName'].startswith('default')]
print(json.dumps(result, indent=2))
" > "$OUT/parameter_groups.json"
echo "[RDS] Saved: $OUT/parameter_groups.json"

echo "[RDS] Fetching DB Option Groups (custom)..."
aws rds describe-option-groups $PROF --output json \
    | python3 -c "
import json, sys
data = json.load(sys.stdin)
result = [g for g in data['OptionGroupsList'] if not g['OptionGroupName'].startswith('default:')]
print(json.dumps(result, indent=2))
" > "$OUT/option_groups.json"
echo "[RDS] Saved: $OUT/option_groups.json"

echo "[RDS] Fetching DB Snapshots (manual)..."
aws rds describe-db-snapshots $PROF --snapshot-type manual \
    --query "DBSnapshots[*].{id:DBSnapshotIdentifier,instance:DBInstanceIdentifier,engine:Engine,status:Status,created:SnapshotCreateTime}" \
    --output json > "$OUT/snapshots.json"
echo "[RDS] Saved: $OUT/snapshots.json"

echo "[RDS] Fetching RDS Proxy resources..."
aws rds describe-db-proxies $PROF \
    --query "DBProxies[*].{name:DBProxyName,arn:DBProxyArn,status:Status,endpoint:Endpoint,vpc:VpcId}" \
    --output json > "$OUT/proxies.json" 2>/dev/null || true
echo "[RDS] Saved: $OUT/proxies.json"

echo
echo "[RDS] Done. Review files in $OUT/"
