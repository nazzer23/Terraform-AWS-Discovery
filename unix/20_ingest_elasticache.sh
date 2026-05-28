#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  20_ingest_elasticache.sh  -  Ingest ElastiCache replication
#                                groups, clusters, subnet groups,
#                                parameter groups
# ============================================================
set -euo pipefail

AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/elasticache"

echo "[ELC] Profile: $AWS_PROFILE"

echo "[ELC] Fetching Redis replication groups..."
aws elasticache describe-replication-groups $PROF \
    --query "ReplicationGroups[*].{id:ReplicationGroupId,description:Description,status:Status,node_type:CacheNodeType,engine_version:EngineVersion,num_clusters:NumCacheClusters,at_rest_encrypted:AtRestEncryptionEnabled,transit_encrypted:TransitEncryptionEnabled,auto_failover:AutomaticFailover,multi_az:MultiAZ,snapshot_retention:SnapshotRetentionLimit,snapshot_window:SnapshotWindow}" \
    --output json > "$OUT/replication_groups.json"
echo "[ELC] Saved: $OUT/replication_groups.json"

echo "[ELC] Fetching Memcached clusters..."
aws elasticache describe-cache-clusters $PROF \
    --query "CacheClusters[?Engine=='memcached'].{id:CacheClusterId,engine:Engine,engine_version:EngineVersion,node_type:CacheNodeType,num_nodes:NumCacheNodes,status:Status,subnet_group:CacheSubnetGroupName,parameter_group:CacheParameterGroup.CacheParameterGroupName}" \
    --output json > "$OUT/clusters.json"
echo "[ELC] Saved: $OUT/clusters.json"

echo "[ELC] Fetching cache subnet groups..."
aws elasticache describe-cache-subnet-groups $PROF \
    --query "CacheSubnetGroups[*].{name:CacheSubnetGroupName,description:CacheSubnetGroupDescription,vpc:VpcId,subnets:Subnets[*].SubnetIdentifier}" \
    --output json > "$OUT/subnet_groups.json"
echo "[ELC] Saved: $OUT/subnet_groups.json"

echo "[ELC] Fetching cache parameter groups..."
aws elasticache describe-cache-parameter-groups $PROF \
    --query "CacheParameterGroups[*].{name:CacheParameterGroupName,family:CacheParameterGroupFamily,description:Description}" \
    --output json > "$OUT/parameter_groups.json"
echo "[ELC] Saved: $OUT/parameter_groups.json"

echo
echo "[ELC] Done. Review files in $OUT/"
