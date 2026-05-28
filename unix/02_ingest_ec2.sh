#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  02_ingest_ec2.sh  -  Ingest EC2 Instances, AMIs, Key Pairs,
#                        Launch Templates, ASGs, EBS, Load Balancers
# ============================================================
set -euo pipefail

AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/ec2"

echo "[EC2] Profile: $AWS_PROFILE"

echo "[EC2] Fetching running/stopped instances..."
aws ec2 describe-instances $PROF \
    --filters "Name=instance-state-name,Values=running,stopped" \
    --query "Reservations[*].Instances[*].{id:InstanceId,type:InstanceType,state:State.Name,vpc:VpcId,subnet:SubnetId,az:Placement.AvailabilityZone,ami:ImageId,key:KeyName,name:Tags[?Key=='Name']|[0].Value}" \
    --output json > "$OUT/instances.json"
echo "[EC2] Saved: $OUT/instances.json"

echo "[EC2] Fetching Key Pairs..."
aws ec2 describe-key-pairs $PROF \
    --query "KeyPairs[*].{id:KeyPairId,name:KeyName,fingerprint:KeyFingerprint}" \
    --output json > "$OUT/key_pairs.json"
echo "[EC2] Saved: $OUT/key_pairs.json"

echo "[EC2] Fetching EBS Volumes..."
aws ec2 describe-volumes $PROF \
    --query "Volumes[*].{id:VolumeId,size:Size,type:VolumeType,az:AvailabilityZone,state:State,encrypted:Encrypted,instance:Attachments[0].InstanceId,name:Tags[?Key=='Name']|[0].Value}" \
    --output json > "$OUT/volumes.json"
echo "[EC2] Saved: $OUT/volumes.json"

echo "[EC2] Fetching EBS Snapshots (owned by account)..."
aws ec2 describe-snapshots $PROF --owner-ids self \
    --query "Snapshots[*].{id:SnapshotId,volume:VolumeId,size:VolumeSize,state:State,name:Tags[?Key=='Name']|[0].Value}" \
    --output json > "$OUT/snapshots.json"
echo "[EC2] Saved: $OUT/snapshots.json"

echo "[EC2] Fetching Launch Templates..."
aws ec2 describe-launch-templates $PROF \
    --query "LaunchTemplates[*].{id:LaunchTemplateId,name:LaunchTemplateName,version:LatestVersionNumber}" \
    --output json > "$OUT/launch_templates.json"
echo "[EC2] Saved: $OUT/launch_templates.json"

echo "[EC2] Fetching Auto Scaling Groups..."
aws autoscaling describe-auto-scaling-groups $PROF \
    --query "AutoScalingGroups[*].{name:AutoScalingGroupName,minSize:MinSize,maxSize:MaxSize,desired:DesiredCapacity,lt:LaunchTemplate.LaunchTemplateName,lc:LaunchConfigurationName}" \
    --output json > "$OUT/asg.json"
echo "[EC2] Saved: $OUT/asg.json"

echo "[EC2] Fetching Application/Network Load Balancers..."
aws elbv2 describe-load-balancers $PROF \
    --query "LoadBalancers[*].{arn:LoadBalancerArn,name:LoadBalancerName,type:Type,scheme:Scheme,vpc:VpcId,dns:DNSName,state:State.Code,subnets:AvailabilityZones[*].SubnetId,security_groups:SecurityGroups}" \
    --output json > "$OUT/alb_nlb.json"
echo "[EC2] Saved: $OUT/alb_nlb.json"

echo "[EC2] Fetching ALB/NLB listeners (per load balancer)..."
python3 -c "import json,sys; [print(lb['name']+'|'+lb['arn']) for lb in json.load(open(sys.argv[1])) if lb.get('arn')]" "$OUT/alb_nlb.json" \
    | while IFS='|' read -r LB_NAME LB_ARN; do
        echo "  [EC2] Listeners: $LB_NAME"
        aws elbv2 describe-listeners $PROF --load-balancer-arn "$LB_ARN" \
            --output json > "$OUT/lb_${LB_NAME}_listeners.json" 2>/dev/null || true
    done
echo "[EC2] Listener files saved to $OUT/"

echo "[EC2] Fetching Target Groups..."
aws elbv2 describe-target-groups $PROF \
    --query "TargetGroups[*].{arn:TargetGroupArn,name:TargetGroupName,protocol:Protocol,port:Port,vpc:VpcId,type:TargetType}" \
    --output json > "$OUT/target_groups.json"
echo "[EC2] Saved: $OUT/target_groups.json"

echo "[EC2] Fetching Classic Load Balancers..."
aws elb describe-load-balancers $PROF \
    --query "LoadBalancerDescriptions[*].{name:LoadBalancerName,dns:DNSName,vpc:VPCId,scheme:Scheme,subnets:Subnets,security_groups:SecurityGroups,listeners:ListenerDescriptions[*].Listener}" \
    --output json > "$OUT/elb_classic.json" 2>/dev/null || true
echo "[EC2] Saved: $OUT/elb_classic.json"

echo "[EC2] Fetching account-owned AMIs..."
aws ec2 describe-images $PROF --owners self \
    --query "Images[*].{id:ImageId,name:Name,description:Description,state:State,created:CreationDate,rootDevice:RootDeviceName,virtualization:VirtualizationType,architecture:Architecture,blockDeviceMappings:BlockDeviceMappings}" \
    --output json > "$OUT/amis.json"
echo "[EC2] Saved: $OUT/amis.json"

echo
echo "[EC2] Done. Review files in $OUT/"
