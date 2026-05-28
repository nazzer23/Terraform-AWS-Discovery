#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  07_ingest_sg.sh  -  Ingest Security Groups, NACLs,
#                       VPC Endpoints, Flow Logs, Prefix Lists
# ============================================================
set -euo pipefail

AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/sg"

echo "[SG] Profile: $AWS_PROFILE"

echo "[SG] Fetching Security Groups..."
aws ec2 describe-security-groups $PROF \
    --query "SecurityGroups[*].{id:GroupId,name:GroupName,description:Description,vpc:VpcId,inbound:IpPermissions,outbound:IpPermissionsEgress}" \
    --output json > "$OUT/security_groups.json"
echo "[SG] Saved: $OUT/security_groups.json"

echo "[SG] Fetching Network ACLs..."
aws ec2 describe-network-acls $PROF \
    --query "NetworkAcls[*].{id:NetworkAclId,vpc:VpcId,default:IsDefault,entries:Entries,associations:Associations,name:Tags[?Key=='Name']|[0].Value}" \
    --output json > "$OUT/nacls.json"
echo "[SG] Saved: $OUT/nacls.json"

echo "[SG] Fetching VPC Endpoints..."
aws ec2 describe-vpc-endpoints $PROF \
    --query "VpcEndpoints[?State=='available'].{id:VpcEndpointId,type:VpcEndpointType,service:ServiceName,vpc:VpcId,state:State,name:Tags[?Key=='Name']|[0].Value}" \
    --output json > "$OUT/vpc_endpoints.json"
echo "[SG] Saved: $OUT/vpc_endpoints.json"

echo "[SG] Fetching VPC Flow Logs..."
aws ec2 describe-flow-logs $PROF \
    --query "FlowLogs[*].{id:FlowLogId,resource:ResourceId,destination:LogDestination,destinationType:LogDestinationType,status:FlowLogStatus,trafficType:TrafficType}" \
    --output json > "$OUT/flow_logs.json"
echo "[SG] Saved: $OUT/flow_logs.json"

echo "[SG] Fetching Prefix Lists (account-owned)..."
aws ec2 describe-managed-prefix-lists $PROF --output json \
    | python3 -c "
import json, sys
data = json.load(sys.stdin)
result = [p for p in data['PrefixLists'] if p.get('OwnerId') not in ('AWS',)]
print(json.dumps(result, indent=2))
" > "$OUT/prefix_lists.json"
echo "[SG] Saved: $OUT/prefix_lists.json"

echo
echo "[SG] Done. Review files in $OUT/"
