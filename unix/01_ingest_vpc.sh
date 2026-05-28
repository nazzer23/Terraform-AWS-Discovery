#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  01_ingest_vpc.sh  -  Ingest VPCs, Subnets, Route Tables,
#                        Internet Gateways, NAT Gateways
# ============================================================
set -euo pipefail

AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/vpc"

echo "[VPC] Profile: $AWS_PROFILE"

echo "[VPC] Fetching VPCs..."
aws ec2 describe-vpcs $PROF \
    --query "Vpcs[*].{id:VpcId,cidr:CidrBlock,name:Tags[?Key=='Name']|[0].Value,default:IsDefault}" \
    --output json > "$OUT/vpcs.json"
echo "[VPC] Saved: $OUT/vpcs.json"

echo "[VPC] Fetching Subnets..."
aws ec2 describe-subnets $PROF \
    --query "Subnets[*].{id:SubnetId,vpc:VpcId,cidr:CidrBlock,az:AvailabilityZone,name:Tags[?Key=='Name']|[0].Value}" \
    --output json > "$OUT/subnets.json"
echo "[VPC] Saved: $OUT/subnets.json"

echo "[VPC] Fetching Route Tables..."
aws ec2 describe-route-tables $PROF \
    --query "RouteTables[*].{id:RouteTableId,vpc:VpcId,name:Tags[?Key=='Name']|[0].Value}" \
    --output json > "$OUT/route_tables.json"
echo "[VPC] Saved: $OUT/route_tables.json"

echo "[VPC] Fetching Internet Gateways..."
aws ec2 describe-internet-gateways $PROF \
    --query "InternetGateways[*].{id:InternetGatewayId,vpc:Attachments[0].VpcId,name:Tags[?Key=='Name']|[0].Value}" \
    --output json > "$OUT/igws.json"
echo "[VPC] Saved: $OUT/igws.json"

echo "[VPC] Fetching NAT Gateways..."
aws ec2 describe-nat-gateways $PROF \
    --query "NatGateways[?State=='available'].{id:NatGatewayId,subnet:SubnetId,vpc:VpcId,name:Tags[?Key=='Name']|[0].Value}" \
    --output json > "$OUT/nat_gateways.json"
echo "[VPC] Saved: $OUT/nat_gateways.json"

echo "[VPC] Fetching VPC Peering Connections..."
aws ec2 describe-vpc-peering-connections $PROF \
    --query "VpcPeeringConnections[?Status.Code=='active'].{id:VpcPeeringConnectionId,requester:RequesterVpcInfo.VpcId,accepter:AccepterVpcInfo.VpcId,name:Tags[?Key=='Name']|[0].Value}" \
    --output json > "$OUT/vpc_peering.json" 2>/dev/null || true
echo "[VPC] Saved: $OUT/vpc_peering.json"

echo "[VPC] Fetching Elastic IPs..."
aws ec2 describe-addresses $PROF \
    --query "Addresses[*].{alloc:AllocationId,ip:PublicIp,instance:InstanceId,name:Tags[?Key=='Name']|[0].Value}" \
    --output json > "$OUT/eips.json"
echo "[VPC] Saved: $OUT/eips.json"

echo
echo "[VPC] Done. Review files in $OUT/"
