#!/usr/bin/env python3
"""
generate_resources.py
Reads AWS resource inventory from imported/<profile>/ and writes Terraform files.
"""

import json, pathlib, re, shutil, sys

# ── Helpers ────────────────────────────────────────────────────────────────────

def safe(s):
    if s is None:
        return "unnamed"
    return re.sub(r'[^a-zA-Z0-9_]', '_', str(s))

def load(path):
    if not path.exists():
        return []
    try:
        data = json.loads(path.read_text(encoding='utf-8'))
        return data if isinstance(data, list) else []
    except Exception as e:
        print(f"[WARN] Could not parse {path}: {e}")
        return []

def load_dict(path):
    if not path.exists():
        return {}
    try:
        return json.loads(path.read_text(encoding='utf-8'))
    except Exception as e:
        print(f"[WARN] Could not parse {path}: {e}")
        return {}

def tags_hcl(name, indent="  "):
    if not name or str(name).lower() == "none":
        return ""
    escaped = str(name).replace('"', '\\"')
    return f'\n{indent}tags = {{\n{indent}  Name = "{escaped}"\n{indent}}}\n'

def write_file(path, lines):
    content = "\n".join(lines) if isinstance(lines, list) else lines
    path.write_text(content, encoding='utf-8')
    print(f"[GEN] {path}")

# ── Args ───────────────────────────────────────────────────────────────────────

if len(sys.argv) < 3:
    print("Usage: python generate_resources.py <profile> <region>")
    sys.exit(1)

profile = sys.argv[1]
region  = sys.argv[2]
BASE    = pathlib.Path(f"imported/{profile}/{region}")
OUT     = pathlib.Path(f"generated/{profile}/{region}")
OUT.mkdir(parents=True, exist_ok=True)
POLICIES = OUT / "policies"
POLICIES.mkdir(exist_ok=True)

if not BASE.exists():
    print(f"[ERROR] No imported data at {BASE}. Run ingestion scripts first.")
    sys.exit(1)

# ── Load inventory ─────────────────────────────────────────────────────────────

vpcs         = load(BASE / "vpc" / "vpcs.json")
subnets      = load(BASE / "vpc" / "subnets.json")
rtables      = load(BASE / "vpc" / "route_tables.json")
igws         = load(BASE / "vpc" / "igws.json")
nat_gws      = load(BASE / "vpc" / "nat_gateways.json")
eips         = load(BASE / "vpc" / "eips.json")
sgs          = load(BASE / "sg" / "security_groups.json")
buckets      = load(BASE / "s3" / "buckets.json")
roles        = load(BASE / "iam" / "roles.json")
users        = load(BASE / "iam" / "users.json")
db_instances = load(BASE / "rds" / "instances.json")
db_clusters  = load(BASE / "rds" / "clusters.json")
functions    = load(BASE / "lambda" / "functions.json")

alb_nlb       = load(BASE / "ec2" / "alb_nlb.json")
target_groups = load(BASE / "ec2" / "target_groups.json")
elb_classic   = load(BASE / "ec2" / "elb_classic.json")

lb_listener_files = sorted((BASE / "ec2").glob("lb_*_listeners.json")) if (BASE / "ec2").exists() else []

# EC2 instances are nested under reservations
instances_raw = load(BASE / "ec2" / "instances.json")
instances     = [i for reservation in instances_raw for i in reservation]
amis          = load(BASE / "ec2" / "amis.json")

# EKS - load each cluster detail file
eks_cluster_files = sorted((BASE / "eks").glob("cluster_*_detail.json")) if (BASE / "eks").exists() else []
eks_clusters = []
for f in eks_cluster_files:
    d = load_dict(f)
    c = d.get("cluster", {})
    if c:
        eks_clusters.append(c)

eks_nodegroup_files = sorted((BASE / "eks").glob("nodegroup_*_detail.json")) if (BASE / "eks").exists() else []
eks_nodegroups = []
for f in eks_nodegroup_files:
    d = load_dict(f)
    ng = d.get("nodegroup", {})
    if ng:
        eks_nodegroups.append(ng)

eks_fargate_files = sorted((BASE / "eks").glob("fargate_*_detail.json")) if (BASE / "eks").exists() else []
eks_fargate_profiles = []
for f in eks_fargate_files:
    d = load_dict(f)
    fp = d.get("fargateProfile", {})
    if fp:
        eks_fargate_profiles.append(fp)

eks_addon_files = sorted((BASE / "eks").glob("addon_*_detail.json")) if (BASE / "eks").exists() else []
eks_addons = []
for f in eks_addon_files:
    d = load_dict(f)
    a = d.get("addon", {})
    if a:
        eks_addons.append(a)

# CloudFront - load per-distribution detail files
cf_dist_files = sorted((BASE / "cloudfront").glob("dist_*_detail.json")) if (BASE / "cloudfront").exists() else []
cf_distributions = []
for f in cf_dist_files:
    d = load_dict(f)
    dist = d.get("Distribution", {})
    if dist:
        cf_distributions.append(dist)

# Route53 - load hosted zones list then per-zone records
r53_zones_raw = load_dict(BASE / "route53" / "zones.json")
r53_zones = r53_zones_raw.get("HostedZones", [])

r53_records = []
for zone in r53_zones:
    zone_id = zone.get("Id", "").split("/")[-1]
    records_file = BASE / "route53" / f"zone_{zone_id}_records.json"
    records_raw = load_dict(records_file)
    for rec in records_raw.get("ResourceRecordSets", []):
        rec["_zone_id"] = zone_id
        rec["_zone_name"] = zone.get("Name", "").rstrip(".")
        r53_records.append(rec)

# Messaging - SNS and SQS
sns_raw = load_dict(BASE / "messaging" / "sns_topics.json")
sns_topics = sns_raw.get("Topics", [])

sqs_raw = load_dict(BASE / "messaging" / "sqs_queues.json")
sqs_queue_urls = sqs_raw.get("QueueUrls", [])

# Secrets Manager and SSM
sm_raw = load_dict(BASE / "secrets" / "secrets_manager.json")
sm_secrets = sm_raw.get("SecretList", [])

ssm_raw = load_dict(BASE / "secrets" / "ssm_parameters.json")
ssm_parameters = ssm_raw.get("Parameters", [])

# KMS - load per-key detail files
kms_key_files = sorted((BASE / "kms").glob("key_*_detail.json")) if (BASE / "kms").exists() else []
kms_keys = []
for f in kms_key_files:
    d = load_dict(f)
    km = d.get("KeyMetadata", {})
    if km:
        kms_keys.append(km)

# AWS Backup
backup_vaults_raw = load_dict(BASE / "backup" / "vaults.json")
backup_vaults = backup_vaults_raw.get("BackupVaultList", [])

backup_plans_raw = load_dict(BASE / "backup" / "plans.json")
backup_plans = backup_plans_raw.get("BackupPlansList", [])

# DLM lifecycle policies
dlm_raw = load_dict(BASE / "backup" / "dlm_policies.json")
dlm_policies = dlm_raw.get("Policies", [])

# ACM — per-certificate detail files
acm_cert_files = sorted((BASE / "acm").glob("cert_*_detail.json")) if (BASE / "acm").exists() else []
acm_certs = []
for f in acm_cert_files:
    cert = load_dict(f).get("Certificate", {})
    if cert:
        acm_certs.append(cert)

# WAF — per-ACL and per-IP-set detail files
waf_acl_files = (
    sorted((BASE / "waf").glob("acl_*_regional_detail.json")) +
    sorted((BASE / "waf").glob("acl_*_cloudfront_detail.json"))
) if (BASE / "waf").exists() else []
waf_ipset_files = sorted((BASE / "waf").glob("ipset_*_regional_detail.json")) if (BASE / "waf").exists() else []

# ElastiCache
elc_replication_groups = load(BASE / "elasticache" / "replication_groups.json")
elc_clusters           = load(BASE / "elasticache" / "clusters.json")
elc_subnet_groups      = load(BASE / "elasticache" / "subnet_groups.json")
elc_param_groups       = load(BASE / "elasticache" / "parameter_groups.json")

# CloudWatch
cw_alarms     = load(BASE / "cloudwatch" / "alarms.json")
cw_log_groups = load(BASE / "cloudwatch" / "log_groups.json")

# ── Import tracking ────────────────────────────────────────────────────────────

cmds   = []
blocks = []
seen   = set()

def add(rtype, rname, rid):
    base_label = f"{rtype}.{rname}"
    label = base_label
    suffix = 1
    while label in seen:
        label = f"{base_label}_{suffix}"
        suffix += 1
    seen.add(label)
    final_name = label.split(".", 1)[1]
    cmds.append(f"terraform import {label} {rid}")
    blocks.append(f'import {{\n  to = {label}\n  id = "{rid}"\n}}\n')
    return final_name

# ── Reference maps ─────────────────────────────────────────────────────────────

vpc_ref    = {}
subnet_ref = {}
eip_ref    = {}
sg_ref     = {}

for v in vpcs:
    vpc_ref[v["id"]] = safe(v.get("name") or v["id"])
for v in subnets:
    subnet_ref[v["id"]] = safe(v.get("name") or v["id"])
for v in eips:
    if v.get("alloc"):
        eip_ref[v["alloc"]] = safe(v.get("name") or v["alloc"])
for v in sgs:
    sg_ref[v["id"]] = safe(v.get("name") or v["id"])

lb_ref = {}
tg_ref = {}
for v in alb_nlb:
    if v.get("arn"):
        lb_ref[v["arn"]] = safe(v.get("name") or v["arn"])
for v in target_groups:
    if v.get("arn"):
        tg_ref[v["arn"]] = safe(v.get("name") or v["arn"])

def vpc_id_ref(raw_id):
    if raw_id in vpc_ref:
        return f"aws_vpc.{vpc_ref[raw_id]}.id"
    return f'"{raw_id}"'

def subnet_id_ref(raw_id):
    if raw_id in subnet_ref:
        return f"aws_subnet.{subnet_ref[raw_id]}.id"
    return f'"{raw_id}"'

# ── provider.tf ────────────────────────────────────────────────────────────────

provider_tf = """\
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region  = var.region
  profile = var.profile
}

data "aws_region" "current" {}
data "aws_caller_identity" "current" {}
"""

# ── variables.tf ───────────────────────────────────────────────────────────────

ami_ids = sorted(set(i.get("ami", "") for i in instances if i.get("ami")))
ami_comments = "\n".join(
    f'    # "{a}" = "ami-REPLACE_FOR_TARGET_REGION"'
    for a in ami_ids
) or '    # no AMIs found'

az_set = sorted(set(s.get("az", "") for s in subnets if s.get("az")))
az_list = ", ".join(f'"{az}"' for az in az_set)

variables_tf = f"""\
variable "region" {{
  description = "Target AWS region"
  type        = string
  default     = "us-east-1"
}}

variable "profile" {{
  description = "AWS CLI profile name"
  type        = string
  default     = "{profile}"
}}

# AMI IDs are region-specific.
# Source AMIs were captured from the ingested region.
# Add an entry for each region you intend to deploy to.
variable "ami_map" {{
  description = "Map of region to AMI ID"
  type        = map(string)
  default = {{
{ami_comments}
  }}
}}

# Availability zones discovered in the source region: {az_list}
# Update these for the target region (e.g. us-east-1a -> eu-west-1a)
variable "availability_zones" {{
  description = "Availability zones to use in the target region"
  type        = list(string)
  default     = [{az_list}]
}}
"""

# ── vpc.tf ─────────────────────────────────────────────────────────────────────

vpc_lines = []

for v in vpcs:
    rname = add("aws_vpc", vpc_ref[v["id"]], v["id"])
    vpc_lines.append(f"""\
resource "aws_vpc" "{rname}" {{
  cidr_block = "{v.get("cidr", "")}"
{tags_hcl(v.get("name"))}\
}}
""")

for v in subnets:
    rname = add("aws_subnet", subnet_ref[v["id"]], v["id"])
    az = v.get("az", "")
    az_idx = az_set.index(az) if az in az_set else 0
    vpc_lines.append(f"""\
resource "aws_subnet" "{rname}" {{
  vpc_id            = {vpc_id_ref(v.get("vpc", ""))}
  cidr_block        = "{v.get("cidr", "")}"
  availability_zone = var.availability_zones[{az_idx}] # source: {az}
{tags_hcl(v.get("name"))}\
}}
""")

for v in igws:
    rname = add("aws_internet_gateway", safe(v.get("name") or v["id"]), v["id"])
    vpc_lines.append(f"""\
resource "aws_internet_gateway" "{rname}" {{
  vpc_id = {vpc_id_ref(v.get("vpc", ""))}
{tags_hcl(v.get("name"))}\
}}
""")

for v in rtables:
    rname = add("aws_route_table", safe(v.get("name") or v["id"]), v["id"])
    vpc_lines.append(f"""\
resource "aws_route_table" "{rname}" {{
  vpc_id = {vpc_id_ref(v.get("vpc", ""))}
{tags_hcl(v.get("name"))}\
}}
""")

for v in eips:
    if not v.get("alloc"):
        continue
    rname = add("aws_eip", eip_ref[v["alloc"]], v["alloc"])
    vpc_lines.append(f"""\
resource "aws_eip" "{rname}" {{
  domain = "vpc"
{tags_hcl(v.get("name"))}\
}}
""")

for v in nat_gws:
    rname = add("aws_nat_gateway", safe(v.get("name") or v["id"]), v["id"])
    vpc_lines.append(f"""\
resource "aws_nat_gateway" "{rname}" {{
  subnet_id     = {subnet_id_ref(v.get("subnet", ""))}
  allocation_id = # TODO: reference aws_eip allocation for this NAT gateway
{tags_hcl(v.get("name"))}\
}}
""")

# ── sg.tf ──────────────────────────────────────────────────────────────────────

def sg_rules_hcl(rules, direction):
    rule_blocks = []
    for rule in rules:
        proto     = rule.get("IpProtocol", "-1")
        from_port = rule.get("FromPort", 0)
        to_port   = rule.get("ToPort",   0)
        if proto == "-1":
            from_port, to_port = 0, 0

        cidr4  = [r["CidrIp"]   for r in rule.get("IpRanges",   []) if r.get("CidrIp")]
        cidr6  = [r["CidrIpv6"] for r in rule.get("Ipv6Ranges", []) if r.get("CidrIpv6")]
        src_sgs = [p["GroupId"] for p in rule.get("UserIdGroupPairs", []) if p.get("GroupId")]
        pl_ids  = [p["PrefixListId"] for p in rule.get("PrefixListIds", []) if p.get("PrefixListId")]

        cidr4_str = "[" + ", ".join(f'"{c}"' for c in cidr4)  + "]" if cidr4  else "[]"
        cidr6_str = "[" + ", ".join(f'"{c}"' for c in cidr6)  + "]" if cidr6  else "[]"
        pl_str    = "[" + ", ".join(f'"{p}"' for p in pl_ids) + "]" if pl_ids else "[]"

        sg_refs = []
        for sg_id in src_sgs:
            if sg_id in sg_ref:
                sg_refs.append(f"aws_security_group.{sg_ref[sg_id]}.id")
            else:
                sg_refs.append(f'"{sg_id}"')
        sg_str = "[" + ", ".join(sg_refs) + "]" if sg_refs else "[]"

        rule_blocks.append(f"""\
  {direction} {{
    from_port        = {from_port}
    to_port          = {to_port}
    protocol         = "{proto}"
    cidr_blocks      = {cidr4_str}
    ipv6_cidr_blocks = {cidr6_str}
    security_groups  = {sg_str}
    prefix_list_ids  = {pl_str}
  }}""")
    return "\n".join(rule_blocks)

sg_lines = []

for v in sgs:
    rname    = add("aws_security_group", sg_ref[v["id"]], v["id"])
    desc     = v.get("description", "").replace('"', '\\"')
    ingress  = sg_rules_hcl(v.get("inbound",  []), "ingress")
    egress   = sg_rules_hcl(v.get("outbound", []), "egress")
    rules_str = "\n".join(filter(None, [ingress, egress]))
    sg_lines.append(f"""\
resource "aws_security_group" "{rname}" {{
  name        = "{v.get("name", "")}"
  description = "{desc}"
  vpc_id      = {vpc_id_ref(v.get("vpc", ""))}
{rules_str}
{tags_hcl(v.get("name"))}\
}}
""")

# ── amis.tf ────────────────────────────────────────────────────────────────────

ami_lines = []

for v in amis:
    if v.get("state") != "available":
        continue
    rname = add("aws_ami", safe(v.get("name") or v["id"]), v["id"])
    name_escaped = (v.get("name") or "").replace('"', '\\"')
    desc_escaped = (v.get("description") or "").replace('"', '\\"')

    bdm_blocks = []
    for bdm in v.get("blockDeviceMappings", []):
        ebs = bdm.get("Ebs") or bdm.get("ebs", {})
        if not ebs or not ebs.get("SnapshotId", ebs.get("snapshotId")):
            continue
        snap_id  = ebs.get("SnapshotId",  ebs.get("snapshotId",  ""))
        vol_size = ebs.get("VolumeSize",  ebs.get("volumeSize",  8))
        vol_type = ebs.get("VolumeType",  ebs.get("volumeType",  "gp2"))
        enc      = str(ebs.get("Encrypted", ebs.get("encrypted", False))).lower()
        device   = bdm.get("DeviceName", bdm.get("deviceName", "/dev/xvda"))
        bdm_blocks.append(f"""\
  ebs_block_device {{
    device_name = "{device}"
    snapshot_id = "{snap_id}"
    volume_size = {vol_size}
    volume_type = "{vol_type}"
    encrypted   = {enc}
    # NOTE: snapshot IDs are region-specific.
  }}""")

    bdm_str = "\n".join(bdm_blocks)

    ami_lines.append(f"""\
resource "aws_ami" "{rname}" {{
  name                = "{name_escaped}"
  description         = "{desc_escaped}"
  virtualization_type = "{v.get("virtualization", "hvm")}"
  root_device_name    = "{v.get("rootDevice", "/dev/xvda")}"
  architecture        = "{v.get("architecture", "x86_64")}"
{bdm_str}
}}

# To copy this AMI to a new region instead of re-registering it:
# resource "aws_ami_copy" "{rname}_copy" {{
#   name              = "{name_escaped}"
#   source_ami_id     = "{v["id"]}"
#   source_ami_region = "SOURCE_REGION_HERE"
#   encrypted         = true
# }}

""")

# ── ec2.tf ─────────────────────────────────────────────────────────────────────

ec2_lines = []

for v in instances:
    rname = add("aws_instance", safe(v.get("name") or v["id"]), v["id"])
    ec2_lines.append(f"""\
resource "aws_instance" "{rname}" {{
  # AMI IDs differ per region - populate var.ami_map for the target region
  ami           = lookup(var.ami_map, var.region, "REPLACE_AMI_FOR_TARGET_REGION")
  # source AMI: {v.get("ami", "")}
  instance_type = "{v.get("type", "")}"
  subnet_id     = {subnet_id_ref(v.get("subnet", ""))}
  key_name      = "{v.get("key") or ""}"
  # NOTE: add vpc_security_group_ids referencing aws_security_group resources
{tags_hcl(v.get("name"))}\
}}
""")

# ── s3.tf ──────────────────────────────────────────────────────────────────────

s3_lines = []

for v in buckets:
    rname = add("aws_s3_bucket", safe(v["name"]), v["name"])
    s3_lines.append(f"""\
resource "aws_s3_bucket" "{rname}" {{
  bucket = "{v["name"]}"
  # NOTE: S3 bucket names are globally unique.
  #       Rename this bucket if deploying to a different account.
}}
""")

# ── iam.tf ─────────────────────────────────────────────────────────────────────

iam_lines = []

for v in roles:
    rname = add("aws_iam_role", safe(v["name"]), v["name"])
    trust_src = BASE / "iam" / f"role_{v['name']}_trust.json"
    trust_dst = POLICIES / f"role_{safe(v['name'])}_trust.json"
    if trust_src.exists():
        shutil.copy(trust_src, trust_dst)
        trust_ref = f'file("${{path.module}}/policies/role_{safe(v["name"])}_trust.json")'
    else:
        trust_ref = '"" # TODO: add assume_role_policy JSON'
    iam_lines.append(f"""\
resource "aws_iam_role" "{rname}" {{
  name               = "{v["name"]}"
  assume_role_policy = {trust_ref}
  # NOTE: attach policies via aws_iam_role_policy_attachment resources
}}
""")

for v in users:
    rname = add("aws_iam_user", safe(v["name"]), v["name"])
    iam_lines.append(f"""\
resource "aws_iam_user" "{rname}" {{
  name = "{v["name"]}"
}}
""")

# ── rds.tf ─────────────────────────────────────────────────────────────────────

rds_lines = []

for v in db_instances:
    rname = add("aws_db_instance", safe(v["id"]), v["id"])
    rds_lines.append(f"""\
resource "aws_db_instance" "{rname}" {{
  identifier        = "{v["id"]}"
  instance_class    = "{v.get("class", "")}"
  engine            = "{v.get("engine", "")}"
  engine_version    = "{v.get("engineVersion", "")}"
  multi_az          = {str(v.get("multiAZ", False)).lower()}
  storage_encrypted = {str(v.get("encrypted", False)).lower()}
  allocated_storage = {v.get("storage", 20)}
  skip_final_snapshot = true
  # NOTE: password, db_subnet_group_name, vpc_security_group_ids must be set
}}
""")

for v in db_clusters:
    rname = add("aws_rds_cluster", safe(v["id"]), v["id"])
    rds_lines.append(f"""\
resource "aws_rds_cluster" "{rname}" {{
  cluster_identifier = "{v["id"]}"
  engine             = "{v.get("engine", "")}"
  engine_version     = "{v.get("engineVersion", "")}"
  skip_final_snapshot = true
  # NOTE: master_password, db_subnet_group_name, vpc_security_group_ids required
}}
""")

# ── lambda.tf ──────────────────────────────────────────────────────────────────

lambda_lines = []

for v in functions:
    rname = add("aws_lambda_function", safe(v["name"]), v["name"])
    role_arn = v.get("role", "")
    lambda_lines.append(f"""\
resource "aws_lambda_function" "{rname}" {{
  function_name = "{v["name"]}"
  role          = "{role_arn}"
  # NOTE: role ARN above is account/region-specific - update for target region
  runtime       = "{v.get("runtime", "")}"
  handler       = "{v.get("handler", "")}"
  memory_size   = {v.get("memory", 128)}
  timeout       = {v.get("timeout", 3)}
  # NOTE: add filename or s3_bucket/s3_key pointing to your deployment package
}}
""")

# ── elb.tf (ALB/NLB, Target Groups, Listeners, Classic ELB) ───────────────────

elb_lines = []

# aws_lb — Application and Network Load Balancers
for v in alb_nlb:
    if not v.get("arn"):
        continue
    rname    = add("aws_lb", lb_ref[v["arn"]], v["arn"])
    internal = str(v.get("scheme", "") == "internal").lower()
    lb_type  = v.get("type", "application")

    raw_subnets = v.get("subnets") or []
    subnets_str = "[" + ", ".join(subnet_id_ref(s) for s in raw_subnets) + "]"

    raw_sgs  = v.get("security_groups") or []
    sg_parts = []
    for sg_id in raw_sgs:
        if sg_id in sg_ref:
            sg_parts.append(f"aws_security_group.{sg_ref[sg_id]}.id")
        else:
            sg_parts.append(f'"{sg_id}"')

    if lb_type == "application" and sg_parts:
        sg_block = "  security_groups            = [" + ", ".join(sg_parts) + "]\n"
    elif lb_type == "application":
        sg_block = "  # NOTE: add security_groups for this ALB\n"
    else:
        sg_block = ""

    elb_lines.append(f"""\
resource "aws_lb" "{rname}" {{
  name                       = "{v["name"]}"
  internal                   = {internal}
  load_balancer_type         = "{lb_type}"
  subnets                    = {subnets_str}
{sg_block}  enable_deletion_protection = false
{tags_hcl(v.get("name"))}\
}}
""")

# aws_lb_target_group
for v in target_groups:
    if not v.get("arn"):
        continue
    rname = add("aws_lb_target_group", tg_ref[v["arn"]], v["arn"])
    ttype = v.get("type") or "instance"

    if ttype == "lambda":
        elb_lines.append(f"""\
resource "aws_lb_target_group" "{rname}" {{
  name        = "{v["name"]}"
  target_type = "lambda"
}}
""")
    else:
        port_line  = f"  port        = {v['port']}\n"        if v.get("port")     else ""
        proto_line = f'  protocol    = "{v["protocol"]}"\n'  if v.get("protocol") else ""
        vpc_line   = f"  vpc_id      = {vpc_id_ref(v['vpc'])}\n" if v.get("vpc") else ""
        elb_lines.append(f"""\
resource "aws_lb_target_group" "{rname}" {{
  name        = "{v["name"]}"
{port_line}{proto_line}  target_type = "{ttype}"
{vpc_line}\
}}
""")

# aws_lb_listener — one file per LB, loaded by glob
for lf in lb_listener_files:
    d = load_dict(lf)
    for lst in d.get("Listeners", []):
        lst_arn  = lst.get("ListenerArn", "")
        lb_arn   = lst.get("LoadBalancerArn", "")
        port     = lst.get("Port", 80)
        protocol = lst.get("Protocol", "HTTP")
        ssl_pol  = lst.get("SslPolicy", "")
        certs    = lst.get("Certificates", [])

        lb_rname   = lb_ref.get(lb_arn, "")
        lb_ref_str = f"aws_lb.{lb_rname}.arn" if lb_rname else f'"{lb_arn}"'
        rname      = add("aws_lb_listener", safe(f"{lb_rname or 'lb'}_{port}"), lst_arn)

        default_acts = lst.get("DefaultActions", [])
        if default_acts:
            act         = default_acts[0]
            action_type = act.get("Type", "forward")
            if action_type == "forward":
                tg_arn     = act.get("TargetGroupArn", "")
                tg_rname   = tg_ref.get(tg_arn, "")
                tg_ref_str = f"aws_lb_target_group.{tg_rname}.arn" if tg_rname else f'"{tg_arn}"'
                action_block = (
                    f'  default_action {{\n'
                    f'    type             = "forward"\n'
                    f'    target_group_arn = {tg_ref_str}\n'
                    f'  }}\n'
                )
            elif action_type == "redirect":
                rc = act.get("RedirectConfig", {})
                action_block = (
                    f'  default_action {{\n'
                    f'    type = "redirect"\n'
                    f'    redirect {{\n'
                    f'      port        = "{rc.get("Port", "443")}"\n'
                    f'      protocol    = "{rc.get("Protocol", "HTTPS")}"\n'
                    f'      status_code = "{rc.get("StatusCode", "HTTP_301")}"\n'
                    f'    }}\n'
                    f'  }}\n'
                )
            else:
                action_block = (
                    f'  default_action {{\n'
                    f'    type = "{action_type}"\n'
                    f'    # NOTE: review this default action configuration\n'
                    f'  }}\n'
                )
        else:
            action_block = '  # NOTE: add default_action block\n'

        cert_lines = ""
        if ssl_pol:
            cert_lines += f'  ssl_policy      = "{ssl_pol}"\n'
        if certs:
            cert_lines += f'  certificate_arn = "{certs[0].get("CertificateArn", "")}"\n'

        elb_lines.append(f"""\
resource "aws_lb_listener" "{rname}" {{
  load_balancer_arn = {lb_ref_str}
  port              = {port}
  protocol          = "{protocol}"
{cert_lines}{action_block}\
}}
""")

# aws_elb — Classic Load Balancers
for v in elb_classic:
    if not v.get("name"):
        continue
    rname    = add("aws_elb", safe(v["name"]), v["name"])
    internal = str(v.get("scheme", "") == "internal").lower()

    raw_subnets = v.get("subnets") or []
    subnets_str = "[" + ", ".join(subnet_id_ref(s) for s in raw_subnets) + "]"

    raw_sgs  = v.get("security_groups") or []
    sg_parts = []
    for sg_id in raw_sgs:
        if sg_id in sg_ref:
            sg_parts.append(f"aws_security_group.{sg_ref[sg_id]}.id")
        else:
            sg_parts.append(f'"{sg_id}"')
    sg_str = "[" + ", ".join(sg_parts) + "]" if sg_parts else "[]"

    listeners = v.get("listeners") or []
    if not listeners:
        listeners = [{"LoadBalancerPort": 80, "Protocol": "HTTP",
                      "InstancePort": 80, "InstanceProtocol": "HTTP"}]
    listener_blocks = []
    for lst in listeners:
        listener_blocks.append(f"""\
  listener {{
    instance_port     = {lst.get("InstancePort", 80)}
    instance_protocol = "{lst.get("InstanceProtocol", "HTTP")}"
    lb_port           = {lst.get("LoadBalancerPort", 80)}
    lb_protocol       = "{lst.get("Protocol", "HTTP")}"
  }}""")

    elb_lines.append(f"""\
resource "aws_elb" "{rname}" {{
  name            = "{v["name"]}"
  internal        = {internal}
  subnets         = {subnets_str}
  security_groups = {sg_str}

{chr(10).join(listener_blocks)}
{tags_hcl(v.get("name"))}\
}}
""")

# ── eks.tf ─────────────────────────────────────────────────────────────────────

eks_lines = []

for c in eks_clusters:
    name  = c.get("name", "")
    arn   = c.get("arn", "")
    rname = add("aws_eks_cluster", safe(name), name)
    ver   = c.get("version", "")
    role_arn = c.get("roleArn", "")
    # Extract subnet IDs and SG IDs from resourcesVpcConfig
    vpc_cfg      = c.get("resourcesVpcConfig", {})
    subnet_ids   = vpc_cfg.get("subnetIds", [])
    sg_ids       = vpc_cfg.get("securityGroupIds", [])
    endpoint_pub = str(vpc_cfg.get("endpointPublicAccess", True)).lower()
    endpoint_prv = str(vpc_cfg.get("endpointPrivateAccess", False)).lower()
    subnets_str  = "[" + ", ".join(subnet_id_ref(s) for s in subnet_ids) + "]"
    sg_str       = "[" + ", ".join(f'"{s}"' for s in sg_ids) + "]"

    eks_lines.append(f"""\
resource "aws_eks_cluster" "{rname}" {{
  name     = "{name}"
  version  = "{ver}"
  role_arn = "{role_arn}"
  # NOTE: role ARN is account/region-specific - update for target region

  vpc_config {{
    subnet_ids              = {subnets_str}
    security_group_ids      = {sg_str}
    endpoint_public_access  = {endpoint_pub}
    endpoint_private_access = {endpoint_prv}
  }}
}}
""")

for ng in eks_nodegroups:
    cluster_name = ng.get("clusterName", "")
    ng_name      = ng.get("nodegroupName", "")
    rname        = add("aws_eks_node_group", safe(f"{cluster_name}_{ng_name}"), f"{cluster_name}:{ng_name}")
    role_arn     = ng.get("nodeRole", "")
    ng_subnets   = ng.get("subnets", [])
    subnets_str  = "[" + ", ".join(subnet_id_ref(s) for s in ng_subnets) + "]"
    scaling      = ng.get("scalingConfig", {})
    ami_type     = ng.get("amiType", "AL2_x86_64")
    instance_types = ng.get("instanceTypes", ["t3.medium"])
    inst_str     = "[" + ", ".join(f'"{i}"' for i in instance_types) + "]"

    eks_lines.append(f"""\
resource "aws_eks_node_group" "{rname}" {{
  cluster_name    = "{cluster_name}"
  node_group_name = "{ng_name}"
  node_role_arn   = "{role_arn}"
  # NOTE: role ARN is account/region-specific - update for target region
  subnet_ids      = {subnets_str}
  instance_types  = {inst_str}
  ami_type        = "{ami_type}"

  scaling_config {{
    desired_size = {scaling.get("desiredSize", 1)}
    min_size     = {scaling.get("minSize", 1)}
    max_size     = {scaling.get("maxSize", 3)}
  }}
}}
""")

for fp in eks_fargate_profiles:
    cluster_name  = fp.get("clusterName", "")
    fp_name       = fp.get("fargateProfileName", "")
    rname         = add("aws_eks_fargate_profile", safe(f"{cluster_name}_{fp_name}"), f"{cluster_name}:{fp_name}")
    pod_exec_arn  = fp.get("podExecutionRoleArn", "")
    fp_subnets    = fp.get("subnets", [])
    subnets_str   = "[" + ", ".join(subnet_id_ref(s) for s in fp_subnets) + "]"
    selectors     = fp.get("selectors", [])

    sel_blocks = "\n".join(
        f'  selector {{\n    namespace = "{s.get("namespace", "")}"\n  }}'
        for s in selectors
    )

    eks_lines.append(f"""\
resource "aws_eks_fargate_profile" "{rname}" {{
  cluster_name           = "{cluster_name}"
  fargate_profile_name   = "{fp_name}"
  pod_execution_role_arn = "{pod_exec_arn}"
  # NOTE: pod execution role ARN is account/region-specific
  subnet_ids             = {subnets_str}

{sel_blocks}
}}
""")

for addon in eks_addons:
    cluster_name = addon.get("clusterName", "")
    addon_name   = addon.get("addonName", "")
    rname        = add("aws_eks_addon", safe(f"{cluster_name}_{addon_name}"), f"{cluster_name}:{addon_name}")
    addon_ver    = addon.get("addonVersion", "")

    eks_lines.append(f"""\
resource "aws_eks_addon" "{rname}" {{
  cluster_name  = "{cluster_name}"
  addon_name    = "{addon_name}"
  addon_version = "{addon_ver}"
}}
""")

# ── cloudfront.tf ──────────────────────────────────────────────────────────────

cf_lines = []

for dist in cf_distributions:
    dist_id  = dist.get("Id", "")
    domain   = dist.get("DomainName", "")
    cfg      = dist.get("DistributionConfig", {})
    origins  = cfg.get("Origins", {}).get("Items", [])
    comment  = (cfg.get("Comment") or "").replace('"', '\\"')
    enabled  = str(cfg.get("Enabled", True)).lower()
    price_cls = cfg.get("PriceClass", "PriceClass_All")
    rname    = add("aws_cloudfront_distribution", safe(dist_id), dist_id)

    origin_blocks = []
    for o in origins:
        o_id     = o.get("Id", "").replace('"', '\\"')
        o_domain = o.get("DomainName", "").replace('"', '\\"')
        s3_cfg   = o.get("S3OriginConfig", {})
        oai      = s3_cfg.get("OriginAccessIdentity", "") if s3_cfg else ""
        if s3_cfg is not None and oai is not None:
            origin_access_block = f'\n    s3_origin_config {{\n      origin_access_identity = "{oai}"\n    }}'
        else:
            origin_access_block = "\n    custom_origin_config {\n      http_port              = 80\n      https_port             = 443\n      origin_protocol_policy = \"https-only\"\n      origin_ssl_protocols   = [\"TLSv1.2\"]\n    }"
        origin_blocks.append(f"""\
  origin {{
    domain_name = "{o_domain}"
    origin_id   = "{o_id}"{origin_access_block}
  }}""")

    origins_str = "\n".join(origin_blocks)

    # Default cache behavior
    dcb     = cfg.get("DefaultCacheBehavior", {})
    methods_raw = dcb.get("AllowedMethods", {})
    methods = methods_raw.get("Items", ["GET", "HEAD"]) if isinstance(methods_raw, dict) else ["GET", "HEAD"]
    methods_str = "[" + ", ".join(f'"{m}"' for m in methods) + "]"
    viewer_protocol = dcb.get("ViewerProtocolPolicy", "redirect-to-https")
    target_origin   = dcb.get("TargetOriginId", "")

    cf_lines.append(f"""\
resource "aws_cloudfront_distribution" "{rname}" {{
  comment     = "{comment}"
  enabled     = {enabled}
  price_class = "{price_cls}"
  # NOTE: domain: {domain}

{origins_str}

  default_cache_behavior {{
    allowed_methods        = {methods_str}
    cached_methods         = ["GET", "HEAD"]
    target_origin_id       = "{target_origin}"
    viewer_protocol_policy = "{viewer_protocol}"

    forwarded_values {{
      query_string = false
      cookies {{
        forward = "none"
      }}
    }}
  }}

  restrictions {{
    geo_restriction {{
      restriction_type = "none"
    }}
  }}

  viewer_certificate {{
    cloudfront_default_certificate = true
  }}
}}
""")

# ── route53.tf ─────────────────────────────────────────────────────────────────

r53_lines = []

for zone in r53_zones:
    zone_id   = zone.get("Id", "").split("/")[-1]
    zone_name = zone.get("Name", "").rstrip(".")
    private   = str(zone.get("Config", {}).get("PrivateZone", False)).lower()
    comment   = (zone.get("Config", {}).get("Comment") or "").replace('"', '\\"')
    rname     = add("aws_route53_zone", safe(zone_name or zone_id), zone_id)

    r53_lines.append(f"""\
resource "aws_route53_zone" "{rname}" {{
  name    = "{zone_name}"
  comment = "{comment}"

  # NOTE: for private zones add vpc {{ vpc_id = ... }} block
  # private: {private}
}}
""")

# Generate records - skip SOA and NS at zone apex (managed by AWS)
zone_name_map = {z.get("Id", "").split("/")[-1]: z.get("Name", "").rstrip(".") for z in r53_zones}
for rec in r53_records:
    rec_type  = rec.get("Type", "")
    rec_name  = rec.get("Name", "").rstrip(".")
    zone_id   = rec.get("_zone_id", "")
    zone_name = rec.get("_zone_name", "")
    ttl       = rec.get("TTL", 300)

    # Skip SOA and zone-apex NS (auto-managed by Route53)
    if rec_type == "SOA":
        continue
    if rec_type == "NS" and rec_name == zone_name:
        continue

    # Find the zone resource name for reference
    zone_rname = safe(zone_name or zone_id)
    rname = add("aws_route53_record", safe(f"{zone_name}_{rec_name}_{rec_type}"), f"{zone_id}_{rec_name}_{rec_type}")

    records_list = [r.get("Value", "") for r in rec.get("ResourceRecords", [])]
    records_str  = "[" + ", ".join(f'"{r.replace(chr(34), chr(92)+chr(34))}"' for r in records_list) + "]"

    # Alias record
    alias_target = rec.get("AliasTarget")
    if alias_target:
        alias_dns   = alias_target.get("DNSName", "").rstrip(".")
        alias_zone  = alias_target.get("HostedZoneId", "")
        eval_health = str(alias_target.get("EvaluateTargetHealth", False)).lower()
        r53_lines.append(f"""\
resource "aws_route53_record" "{rname}" {{
  zone_id = aws_route53_zone.{zone_rname}.zone_id
  name    = "{rec_name}"
  type    = "{rec_type}"

  alias {{
    name                   = "{alias_dns}"
    zone_id                = "{alias_zone}"
    evaluate_target_health = {eval_health}
  }}
}}
""")
    else:
        r53_lines.append(f"""\
resource "aws_route53_record" "{rname}" {{
  zone_id = aws_route53_zone.{zone_rname}.zone_id
  name    = "{rec_name}"
  type    = "{rec_type}"
  ttl     = {ttl}
  records = {records_str}
}}
""")

# ── messaging.tf ───────────────────────────────────────────────────────────────

messaging_lines = []

for topic in sns_topics:
    arn   = topic.get("TopicArn", "")
    name  = arn.split(":")[-1] if arn else "unnamed"
    rname = add("aws_sns_topic", safe(name), arn)
    messaging_lines.append(f"""\
resource "aws_sns_topic" "{rname}" {{
  name = "{name}"
}}
""")

for url in sqs_queue_urls:
    name  = url.rstrip("/").split("/")[-1] if url else "unnamed"
    fifo  = str(name.endswith(".fifo")).lower()
    rname = add("aws_sqs_queue", safe(name), url)
    messaging_lines.append(f"""\
resource "aws_sqs_queue" "{rname}" {{
  name       = "{name}"
  fifo_queue = {fifo}
  # NOTE: review visibility_timeout_seconds, message_retention_seconds, etc.
}}
""")

# ── secrets.tf ─────────────────────────────────────────────────────────────────

secrets_lines = []

for secret in sm_secrets:
    arn   = secret.get("ARN", "")
    name  = secret.get("Name", safe(arn))
    rname = add("aws_secretsmanager_secret", safe(name), arn)
    desc  = (secret.get("Description") or "").replace('"', '\\"')
    secrets_lines.append(f"""\
resource "aws_secretsmanager_secret" "{rname}" {{
  name        = "{name}"
  description = "{desc}"
  # NOTE: secret values are intentionally not included.
  #       Set the value separately using aws_secretsmanager_secret_version.
}}
""")

for param in ssm_parameters:
    name      = param.get("Name", "")
    ptype     = param.get("Type", "String")
    rname     = add("aws_ssm_parameter", safe(name), name)
    tier      = param.get("Tier", "Standard")
    data_type = param.get("DataType", "text")
    secrets_lines.append(f"""\
resource "aws_ssm_parameter" "{rname}" {{
  name      = "{name}"
  type      = "{ptype}"
  tier      = "{tier}"
  data_type = "{data_type}"
  value     = "PLACEHOLDER"
  # NOTE: parameter values are intentionally not included.
  #       Replace PLACEHOLDER or manage the value out-of-band.
}}
""")

# ── kms.tf ─────────────────────────────────────────────────────────────────────

kms_lines = []

for key in kms_keys:
    key_id      = key.get("KeyId", "")
    key_arn     = key.get("Arn", "")
    description = (key.get("Description") or "").replace('"', '\\"')
    usage       = key.get("KeyUsage", "ENCRYPT_DECRYPT")
    spec        = key.get("CustomerMasterKeySpec", key.get("KeySpec", "SYMMETRIC_DEFAULT"))
    multi_region = str(key.get("MultiRegion", False)).lower()
    rname       = add("aws_kms_key", safe(key_id), key_id)

    kms_lines.append(f"""\
resource "aws_kms_key" "{rname}" {{
  description             = "{description}"
  key_usage               = "{usage}"
  customer_master_key_spec = "{spec}"
  multi_region            = {multi_region}
  enable_key_rotation     = true
  # NOTE: key policies are stored in imported/<profile>/kms/key_{key_id}_policy.json
  #       Review and attach via policy = file(...) if needed.
}}
""")

    # Aliases for this key - load from the alias file
    kms_dir = BASE / "kms"
    alias_file = kms_dir / f"key_{key_id}_aliases.json"
    aliases_raw = load_dict(alias_file)
    for alias in aliases_raw.get("Aliases", []):
        alias_name = alias.get("AliasName", "")
        if alias_name.startswith("alias/aws/"):
            continue  # skip AWS-managed aliases
        alias_rname = add("aws_kms_alias", safe(alias_name), alias_name)
        kms_lines.append(f"""\
resource "aws_kms_alias" "{alias_rname}" {{
  name          = "{alias_name}"
  target_key_id = aws_kms_key.{rname}.key_id
}}
""")

# ── backup.tf ──────────────────────────────────────────────────────────────────

backup_lines = []

for vault in backup_vaults:
    vault_name = vault.get("BackupVaultName", "")
    vault_arn  = vault.get("BackupVaultArn", "")
    rname      = add("aws_backup_vault", safe(vault_name), vault_name)
    backup_lines.append(f"""\
resource "aws_backup_vault" "{rname}" {{
  name = "{vault_name}"
  # NOTE: kms_key_arn should reference an aws_kms_key resource if encrypted
}}
""")

for plan in backup_plans:
    plan_id      = plan.get("BackupPlanId", "")
    plan_name    = plan.get("BackupPlanName", "")
    plan_arn     = plan.get("BackupPlanArn", "")
    rname        = add("aws_backup_plan", safe(plan_name or plan_id), plan_id)

    # Load full plan detail for rules
    plan_detail  = load_dict(BASE / "backup" / f"plan_{plan_id}_detail.json")
    rules        = plan_detail.get("BackupPlan", {}).get("Rules", [])

    rule_blocks = []
    for rule in rules:
        rule_name     = rule.get("RuleName", "rule")
        target_vault  = rule.get("TargetBackupVaultName", "Default")
        schedule      = rule.get("ScheduleExpression", "cron(0 12 * * ? *)")
        start_window  = rule.get("StartWindowMinutes", 60)
        complete_window = rule.get("CompletionWindowMinutes", 120)
        rule_blocks.append(f"""\
  rule {{
    rule_name         = "{rule_name}"
    target_vault_name = "{target_vault}"
    schedule          = "{schedule}"
    start_window      = {start_window}
    completion_window = {complete_window}
  }}""")

    rules_str = "\n".join(rule_blocks) or ""
    backup_lines.append(f"""\
resource "aws_backup_plan" "{rname}" {{
  name = "{plan_name}"

{rules_str}
}}
""")

# DLM lifecycle policies
for policy in dlm_policies:
    policy_id  = policy.get("PolicyId", "")
    desc       = (policy.get("Description") or "").replace('"', '\\"')
    state      = policy.get("State", "ENABLED")
    exec_role  = policy.get("ExecutionRoleArn", "")
    rname      = add("aws_dlm_lifecycle_policy", safe(policy_id), policy_id)

    backup_lines.append(f"""\
resource "aws_dlm_lifecycle_policy" "{rname}" {{
  description        = "{desc}"
  execution_role_arn = "{exec_role}"
  # NOTE: execution_role_arn is account/region-specific
  state              = "{state}"

  policy_details {{
    resource_types = ["VOLUME"]
    # NOTE: review imported/<profile>/backup/dlm_{policy_id}_detail.json
    #       for full schedule and target_tags configuration
    schedule {{
      name = "default"
      create_rule {{
        interval      = 24
        interval_unit = "HOURS"
        times         = ["23:45"]
      }}
      retain_rule {{
        count = 14
      }}
    }}
    target_tags = {{}}
  }}
}}
""")

# ── acm.tf ─────────────────────────────────────────────────────────────────────

acm_lines = []

for cert in acm_certs:
    arn    = cert.get("CertificateArn", "")
    domain = cert.get("DomainName", "")
    ctype  = cert.get("Type", "AMAZON_ISSUED")
    if not arn:
        continue
    rname = add("aws_acm_certificate", safe(domain or arn), arn)

    if ctype == "AMAZON_ISSUED":
        dom_opts   = cert.get("DomainValidationOptions", [])
        val_method = dom_opts[0].get("ValidationMethod", "DNS") if dom_opts else "DNS"
        sans       = [s for s in cert.get("SubjectAlternativeNames", []) if s != domain]
        sans_str   = "[" + ", ".join(f'"{s}"' for s in sans) + "]" if sans else "[]"
        acm_lines.append(f"""\
resource "aws_acm_certificate" "{rname}" {{
  domain_name               = "{domain}"
  validation_method         = "{val_method}"
  subject_alternative_names = {sans_str}

  lifecycle {{
    create_before_destroy = true
  }}
}}
""")
    else:
        acm_lines.append(f"""\
resource "aws_acm_certificate" "{rname}" {{
  # NOTE: {ctype} certificate — private_key and certificate_body must be supplied
  #       manually; ACM does not store private key material.
  private_key      = file("certs/{safe(domain)}.key")
  certificate_body = file("certs/{safe(domain)}.pem")
  # certificate_chain = file("certs/{safe(domain)}-chain.pem")
}}
""")

# ── waf.tf ─────────────────────────────────────────────────────────────────────

waf_lines = []

for f in waf_acl_files:
    d   = load_dict(f)
    acl = d.get("WebACL", {})
    if not acl:
        continue
    acl_id    = acl.get("Id", "")
    acl_name  = acl.get("Name", "")
    scope     = "CLOUDFRONT" if "cloudfront" in f.name else "REGIONAL"
    import_id = f"{acl_id}/{acl_name}/{scope}"
    rname     = add("aws_wafv2_web_acl", safe(f"{acl_name}_{scope.lower()}"), import_id)

    default_action = acl.get("DefaultAction", {})
    da_block = '  default_action {\n    allow {}\n  }\n' if "Allow" in default_action else '  default_action {\n    block {}\n  }\n'

    vis        = acl.get("VisibilityConfig", {})
    metric     = vis.get("MetricName", safe(acl_name))
    sampled    = str(vis.get("SampledRequestsEnabled", True)).lower()
    cw_enabled = str(vis.get("CloudWatchMetricsEnabled", True)).lower()
    desc       = (acl.get("Description") or "").replace('"', '\\"')

    waf_lines.append(f"""\
resource "aws_wafv2_web_acl" "{rname}" {{
  name        = "{acl_name}"
  scope       = "{scope}"
  description = "{desc}"
  # NOTE: rules are not auto-generated due to their complexity.
  #       After importing, run:
  #         terraform plan -generate-config-out=waf_rules.tf
  #       or add rule blocks manually from imported/<profile>/waf/{f.name}

{da_block}
  visibility_config {{
    cloudwatch_metrics_enabled = {cw_enabled}
    metric_name                = "{metric}"
    sampled_requests_enabled   = {sampled}
  }}
}}
""")

for f in waf_ipset_files:
    d      = load_dict(f)
    ip_set = d.get("IPSet", {})
    if not ip_set:
        continue
    set_id    = ip_set.get("Id", "")
    set_name  = ip_set.get("Name", "")
    ip_ver    = ip_set.get("IPAddressVersion", "IPV4")
    addresses = ip_set.get("Addresses", [])
    desc      = (ip_set.get("Description") or "").replace('"', '\\"')
    addr_str  = "[" + ", ".join(f'"{a}"' for a in addresses) + "]" if addresses else "[]"
    import_id = f"{set_id}/{set_name}/REGIONAL"
    rname     = add("aws_wafv2_ip_set", safe(set_name), import_id)

    waf_lines.append(f"""\
resource "aws_wafv2_ip_set" "{rname}" {{
  name               = "{set_name}"
  description        = "{desc}"
  scope              = "REGIONAL"
  ip_address_version = "{ip_ver}"
  addresses          = {addr_str}
}}
""")

# ── elasticache.tf ─────────────────────────────────────────────────────────────

elc_lines = []

for v in elc_subnet_groups:
    rname    = add("aws_elasticache_subnet_group", safe(v["name"]), v["name"])
    raw_subs = v.get("subnets") or []
    subs_str = "[" + ", ".join(subnet_id_ref(s) for s in raw_subs) + "]"
    desc     = (v.get("description") or "").replace('"', '\\"')
    elc_lines.append(f"""\
resource "aws_elasticache_subnet_group" "{rname}" {{
  name        = "{v["name"]}"
  description = "{desc}"
  subnet_ids  = {subs_str}
}}
""")

for v in elc_param_groups:
    name = v.get("name", "")
    if not name or name.startswith("default."):
        continue
    rname = add("aws_elasticache_parameter_group", safe(name), name)
    desc  = (v.get("description") or "").replace('"', '\\"')
    elc_lines.append(f"""\
resource "aws_elasticache_parameter_group" "{rname}" {{
  name        = "{name}"
  family      = "{v.get("family", "")}"
  description = "{desc}"
}}
""")

for v in elc_replication_groups:
    rname         = add("aws_elasticache_replication_group", safe(v["id"]), v["id"])
    desc          = (v.get("description") or "").replace('"', '\\"')
    auto_failover = str(v.get("auto_failover", "disabled") == "enabled").lower()
    multi_az      = str(v.get("multi_az", "disabled") == "enabled").lower()
    at_rest_enc   = str(v.get("at_rest_encrypted") or False).lower()
    transit_enc   = str(v.get("transit_encrypted") or False).lower()
    snap_ret      = v.get("snapshot_retention") or 0
    snap_win      = v.get("snapshot_window") or ""
    snap_ret_line = f"  snapshot_retention_limit   = {snap_ret}\n" if snap_ret else ""
    snap_win_line = f'  snapshot_window            = "{snap_win}"\n' if snap_win else ""
    elc_lines.append(f"""\
resource "aws_elasticache_replication_group" "{rname}" {{
  replication_group_id       = "{v["id"]}"
  description                = "{desc}"
  node_type                  = "{v.get("node_type", "")}"
  engine_version             = "{v.get("engine_version", "")}"
  num_cache_clusters         = {v.get("num_clusters", 1)}
  automatic_failover_enabled = {auto_failover}
  multi_az_enabled           = {multi_az}
  at_rest_encryption_enabled = {at_rest_enc}
  transit_encryption_enabled = {transit_enc}
{snap_ret_line}{snap_win_line}  # NOTE: subnet_group_name and security_group_ids must be set
}}
""")

for v in elc_clusters:
    rname = add("aws_elasticache_cluster", safe(v["id"]), v["id"])
    elc_lines.append(f"""\
resource "aws_elasticache_cluster" "{rname}" {{
  cluster_id           = "{v["id"]}"
  engine               = "{v.get("engine", "memcached")}"
  engine_version       = "{v.get("engine_version", "")}"
  node_type            = "{v.get("node_type", "")}"
  num_cache_nodes      = {v.get("num_nodes", 1)}
  parameter_group_name = "{v.get("parameter_group", "")}"
  subnet_group_name    = "{v.get("subnet_group", "")}"
  # NOTE: security_group_ids must be set
}}
""")

# ── cloudwatch.tf ──────────────────────────────────────────────────────────────

cw_lines = []

for v in cw_log_groups:
    name = v.get("name", "")
    if not name:
        continue
    rname    = add("aws_cloudwatch_log_group", safe(name), name)
    ret      = v.get("retention")
    kms      = v.get("kms_key", "")
    ret_line = f"  retention_in_days = {ret}\n" if ret else ""
    kms_line = f'  kms_key_id        = "{kms}"\n' if kms else ""
    cw_lines.append(f"""\
resource "aws_cloudwatch_log_group" "{rname}" {{
  name = "{name}"
{ret_line}{kms_line}\
}}
""")

for v in cw_alarms:
    name = v.get("name", "")
    if not name:
        continue
    rname        = add("aws_cloudwatch_metric_alarm", safe(name), name)
    desc         = (v.get("description") or "").replace('"', '\\"')
    actions_en   = str(v.get("actions_enabled", True)).lower()
    alarm_actions = v.get("alarm_actions") or []
    ok_actions    = v.get("ok_actions")    or []
    alarm_str    = "[" + ", ".join(f'"{a}"' for a in alarm_actions) + "]"
    ok_str       = "[" + ", ".join(f'"{a}"' for a in ok_actions)    + "]"

    dims = v.get("dimensions") or []
    dim_block = ""
    for d in dims:
        dim_block += f'  dimensions = {{\n    {d.get("Name","")} = "{d.get("Value","")}"\n  }}\n'

    cw_lines.append(f"""\
resource "aws_cloudwatch_metric_alarm" "{rname}" {{
  alarm_name          = "{name}"
  alarm_description   = "{desc}"
  metric_name         = "{v.get("metric", "")}"
  namespace           = "{v.get("namespace", "")}"
  statistic           = "{v.get("statistic", "Average")}"
  period              = {v.get("period", 300)}
  threshold           = {v.get("threshold", 0)}
  comparison_operator = "{v.get("comparison", "GreaterThanThreshold")}"
  evaluation_periods  = {v.get("evaluation_periods", 1)}
  actions_enabled     = {actions_en}
  alarm_actions       = {alarm_str}
  ok_actions          = {ok_str}
{dim_block}\
}}
""")

# ── Write all files ────────────────────────────────────────────────────────────

write_file(OUT / "provider.tf",      provider_tf)
write_file(OUT / "variables.tf",     variables_tf)
write_file(OUT / "vpc.tf",           vpc_lines)
write_file(OUT / "sg.tf",            sg_lines)
write_file(OUT / "amis.tf",          ami_lines)
write_file(OUT / "ec2.tf",           ec2_lines)
write_file(OUT / "s3.tf",            s3_lines)
write_file(OUT / "iam.tf",           iam_lines)
write_file(OUT / "rds.tf",           rds_lines)
write_file(OUT / "lambda.tf",        lambda_lines)
write_file(OUT / "elb.tf",           elb_lines)
write_file(OUT / "eks.tf",           eks_lines)
write_file(OUT / "cloudfront.tf",    cf_lines)
write_file(OUT / "route53.tf",       r53_lines)
write_file(OUT / "messaging.tf",     messaging_lines)
write_file(OUT / "secrets.tf",       secrets_lines)
write_file(OUT / "kms.tf",           kms_lines)
write_file(OUT / "backup.tf",        backup_lines)
write_file(OUT / "acm.tf",           acm_lines)
write_file(OUT / "waf.tf",           waf_lines)
write_file(OUT / "elasticache.tf",   elc_lines)
write_file(OUT / "cloudwatch.tf",    cw_lines)
write_file(OUT / "import_block.tf",  blocks)
write_file(OUT / "import_commands.sh", cmds)

print(f"""
[GEN] Done. {len(cmds)} resources written to {OUT}/

  Source region workflow (import existing):
    1. cd {OUT}
    2. terraform init
    3. terraform plan          <- will execute import blocks
    4. terraform apply

  New region workflow (create fresh):
    1. cd {OUT}
    2. Edit variables.tf       <- set region, populate ami_map, update availability_zones
    3. Review NOTEs in each .tf file (AMIs, AZs, passwords, ARNs, role ARNs)
    4. Remove import_block.tf  <- not needed for a fresh deployment
    5. terraform init
    6. terraform plan
    7. terraform apply
""")
