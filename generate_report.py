#!/usr/bin/env python3
"""
generate_report.py
Reads imported/<profile>/ JSON inventories and produces:
  report/report.html     - formatted HTML reconciliation report
  report/resources.csv   - flat CSV of every resource across all profiles

Usage:
  python generate_report.py                    # auto-discovers all profiles under imported/
  python generate_report.py prod staging dev   # explicit profile list
"""

import csv, datetime, html, json, pathlib, re, sys

# ── Args / profile+region discovery ──────────────────────────────────────────

IMPORTED = pathlib.Path("imported")
REPORT   = pathlib.Path("report")
REPORT.mkdir(exist_ok=True)

# AWS region pattern: us-east-1, eu-central-1, ap-southeast-2, etc.
_REGION_RE = re.compile(r'^[a-z]+-(?:[a-z]+-){0,2}\d+$')

def _discover_pairs():
    """Return list of (display_key, base_path) for every profile/region found."""
    pairs = []
    if not IMPORTED.exists():
        return pairs
    for prof_dir in sorted(d for d in IMPORTED.iterdir() if d.is_dir()):
        region_dirs = sorted(d for d in prof_dir.iterdir()
                             if d.is_dir() and _REGION_RE.match(d.name))
        if region_dirs:
            for reg_dir in region_dirs:
                pairs.append((f"{prof_dir.name}/{reg_dir.name}", reg_dir))
        else:
            pairs.append((prof_dir.name, prof_dir))
    return pairs

if len(sys.argv) > 1:
    # Accept "profile/region" or plain "profile" args
    pairs = []
    for arg in sys.argv[1:]:
        parts = arg.replace("\\", "/").split("/", 1)
        if len(parts) == 2:
            pairs.append((arg, IMPORTED / parts[0] / parts[1]))
        else:
            pairs.append((arg, IMPORTED / arg))
else:
    pairs = _discover_pairs()
    if not pairs:
        print("[RPT] No imported/ directory found. Run ingestion scripts first.")
        sys.exit(1)

if not pairs:
    print("[RPT] No profiles found.")
    sys.exit(1)

profiles = [key for key, _ in pairs]   # display keys used throughout
pair_map = {key: base for key, base in pairs}

print(f"[RPT] Profiles: {', '.join(profiles)}")

# ── Helpers ───────────────────────────────────────────────────────────────────

def load(path):
    if not path.exists():
        return []
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
        return data if isinstance(data, list) else []
    except Exception:
        return []

def load_dict(path):
    if not path.exists():
        return {}
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return {}

def tag(s):
    return html.escape(str(s)) if s else ""

# ── Inventory builder ─────────────────────────────────────────────────────────

# Each resource is stored as a dict with consistent keys:
#   profile, group, resource_type, id, name, detail, extra
all_resources = []

def rec(profile, group, rtype, rid, name="", detail="", extra=""):
    all_resources.append({
        "profile":       profile,
        "group":         group,
        "resource_type": rtype,
        "id":            str(rid),
        "name":          str(name) if name else "",
        "detail":        str(detail) if detail else "",
        "extra":         str(extra) if extra else "",
    })

# ── Per-profile ingestion ─────────────────────────────────────────────────────

for profile, BASE in pairs:
    if not BASE.exists():
        print(f"[RPT] Skipping {profile} — no data at {BASE}")
        continue

    print(f"[RPT] Reading: {profile}")

    # -- Networking ------------------------------------------------------------
    for v in load(BASE / "vpc" / "vpcs.json"):
        rec(profile, "Networking", "VPC",
            v.get("id",""), v.get("name",""),
            v.get("cidr",""),
            "default" if v.get("default") else "")

    for v in load(BASE / "vpc" / "subnets.json"):
        rec(profile, "Networking", "Subnet",
            v.get("id",""), v.get("name",""),
            v.get("cidr",""),
            v.get("az",""))

    for v in load(BASE / "vpc" / "route_tables.json"):
        rec(profile, "Networking", "Route Table",
            v.get("id",""), v.get("name",""),
            f"vpc:{v.get('vpc','')}")

    for v in load(BASE / "vpc" / "igws.json"):
        rec(profile, "Networking", "Internet Gateway",
            v.get("id",""), v.get("name",""),
            f"vpc:{v.get('vpc','')}")

    for v in load(BASE / "vpc" / "nat_gateways.json"):
        rec(profile, "Networking", "NAT Gateway",
            v.get("id",""), v.get("name",""),
            f"subnet:{v.get('subnet','')}")

    for v in load(BASE / "vpc" / "eips.json"):
        rec(profile, "Networking", "Elastic IP",
            v.get("alloc",""), v.get("name",""),
            v.get("ip",""),
            f"instance:{v.get('instance','')}" if v.get("instance") else "unattached")

    for v in load(BASE / "vpc" / "vpc_peering.json"):
        rec(profile, "Networking", "VPC Peering",
            v.get("id",""), v.get("name",""),
            f"{v.get('requester','')} ↔ {v.get('accepter','')}")

    # -- Security Groups -------------------------------------------------------
    for v in load(BASE / "sg" / "security_groups.json"):
        inbound  = len(v.get("inbound",  []))
        outbound = len(v.get("outbound", []))
        rec(profile, "Networking", "Security Group",
            v.get("id",""), v.get("name",""),
            v.get("description",""),
            f"{inbound} inbound / {outbound} outbound rules")

    for v in load(BASE / "sg" / "nacls.json"):
        rec(profile, "Networking", "Network ACL",
            v.get("id",""), v.get("name",""),
            f"vpc:{v.get('vpc','')}",
            "default" if v.get("default") else "")

    for v in load(BASE / "sg" / "vpc_endpoints.json"):
        rec(profile, "Networking", "VPC Endpoint",
            v.get("id",""), v.get("name",""),
            v.get("service",""),
            v.get("type",""))

    # -- Compute ---------------------------------------------------------------
    instances_raw = load(BASE / "ec2" / "instances.json")
    for reservation in instances_raw:
        if isinstance(reservation, list):
            instances = reservation
        elif isinstance(reservation, dict):
            instances = [reservation]
        else:
            continue
        for v in instances:
            rec(profile, "Compute", "EC2 Instance",
                v.get("id",""), v.get("name",""),
                v.get("type",""),
                f"{v.get('state','')} / {v.get('az','')}")

    for v in load(BASE / "ec2" / "volumes.json"):
        rec(profile, "Compute", "EBS Volume",
            v.get("id",""), v.get("name",""),
            f"{v.get('size','')} GiB  {v.get('type','')}",
            f"encrypted:{v.get('encrypted','')}")

    for v in load(BASE / "ec2" / "amis.json"):
        rec(profile, "Compute", "AMI",
            v.get("id",""), v.get("name",""),
            v.get("state",""),
            v.get("architecture",""))

    for v in load(BASE / "ec2" / "asg.json"):
        rec(profile, "Compute", "Auto Scaling Group",
            v.get("name",""), v.get("name",""),
            f"min:{v.get('minSize','')} desired:{v.get('desired','')} max:{v.get('maxSize','')}")

    for v in load(BASE / "ec2" / "alb_nlb.json"):
        rec(profile, "Compute", "Load Balancer",
            v.get("name",""), v.get("name",""),
            f"{v.get('type','')} / {v.get('scheme','')}",
            v.get("state",""))

    for v in load(BASE / "ec2" / "target_groups.json"):
        rec(profile, "Compute", "Target Group",
            v.get("name",""), v.get("name",""),
            f"{v.get('protocol','')}:{v.get('port','')}",
            v.get("type",""))

    # -- EKS -------------------------------------------------------------------
    for f in sorted((BASE / "eks").glob("cluster_*_detail.json")) if (BASE / "eks").exists() else []:
        c = load_dict(f).get("cluster", {})
        if c:
            rec(profile, "Compute", "EKS Cluster",
                c.get("name",""), c.get("name",""),
                f"v{c.get('version','')}",
                c.get("status",""))

    for f in sorted((BASE / "eks").glob("nodegroup_*_detail.json")) if (BASE / "eks").exists() else []:
        ng = load_dict(f).get("nodegroup", {})
        if ng:
            sc = ng.get("scalingConfig", {})
            rec(profile, "Compute", "EKS Node Group",
                ng.get("nodegroupName",""), ng.get("nodegroupName",""),
                f"cluster:{ng.get('clusterName','')}",
                f"desired:{sc.get('desiredSize','')} min:{sc.get('minSize','')} max:{sc.get('maxSize','')}")

    for f in sorted((BASE / "eks").glob("fargate_*_detail.json")) if (BASE / "eks").exists() else []:
        fp = load_dict(f).get("fargateProfile", {})
        if fp:
            rec(profile, "Compute", "EKS Fargate Profile",
                fp.get("fargateProfileName",""), fp.get("fargateProfileName",""),
                f"cluster:{fp.get('clusterName','')}",
                fp.get("status",""))

    # -- Lambda ----------------------------------------------------------------
    for v in load(BASE / "lambda" / "functions.json"):
        rec(profile, "Serverless", "Lambda Function",
            v.get("name",""), v.get("name",""),
            v.get("runtime",""),
            f"{v.get('memory','')} MB / {v.get('timeout','')}s")

    for v in load(BASE / "lambda" / "layers.json"):
        rec(profile, "Serverless", "Lambda Layer",
            v.get("name",""), v.get("name",""),
            str(v.get("runtime","")[:1] if isinstance(v.get("runtime"), list) else ""))

    # -- Storage ---------------------------------------------------------------
    for v in load(BASE / "s3" / "buckets.json"):
        rec(profile, "Storage", "S3 Bucket",
            v.get("name",""), v.get("name",""),
            v.get("created",""))

    # -- Database --------------------------------------------------------------
    for v in load(BASE / "rds" / "instances.json"):
        rec(profile, "Database", "RDS Instance",
            v.get("id",""), v.get("id",""),
            f"{v.get('engine','')} {v.get('engineVersion','')}",
            f"{v.get('class','')} / encrypted:{v.get('encrypted','')}")

    for v in load(BASE / "rds" / "clusters.json"):
        rec(profile, "Database", "Aurora Cluster",
            v.get("id",""), v.get("id",""),
            f"{v.get('engine','')} {v.get('engineVersion','')}",
            v.get("status",""))

    for v in load(BASE / "rds" / "subnet_groups.json"):
        rec(profile, "Database", "RDS Subnet Group",
            v.get("name",""), v.get("name",""),
            v.get("description",""))

    # -- IAM -------------------------------------------------------------------
    for v in load(BASE / "iam" / "roles.json"):
        rec(profile, "Identity", "IAM Role",
            v.get("name",""), v.get("name",""),
            v.get("path",""))

    for v in load(BASE / "iam" / "users.json"):
        rec(profile, "Identity", "IAM User",
            v.get("name",""), v.get("name",""),
            v.get("arn",""))

    for v in load(BASE / "iam" / "groups.json"):
        rec(profile, "Identity", "IAM Group",
            v.get("name",""), v.get("name",""))

    policies_raw = load_dict(BASE / "iam" / "policies_custom.json")
    for v in (policies_raw if isinstance(policies_raw, list) else []):
        rec(profile, "Identity", "IAM Policy (Custom)",
            v.get("name",""), v.get("name",""),
            f"attachments:{v.get('attachmentCount','')}")

    # -- KMS -------------------------------------------------------------------
    for f in sorted((BASE / "kms").glob("key_*_detail.json")) if (BASE / "kms").exists() else []:
        km = load_dict(f).get("KeyMetadata", {})
        if km:
            rec(profile, "Identity", "KMS Key",
                km.get("KeyId",""), km.get("Description",""),
                km.get("KeyUsage",""),
                f"MultiRegion:{km.get('MultiRegion','')}")

    # -- CloudFront ------------------------------------------------------------
    for f in sorted((BASE / "cloudfront").glob("dist_*_detail.json")) if (BASE / "cloudfront").exists() else []:
        dist = load_dict(f).get("Distribution", {})
        if dist:
            cfg = dist.get("DistributionConfig", {})
            rec(profile, "CDN & Messaging", "CloudFront Distribution",
                dist.get("Id",""), cfg.get("Comment",""),
                dist.get("DomainName",""),
                "enabled" if cfg.get("Enabled") else "disabled")

    # -- Route53 ---------------------------------------------------------------
    r53_zones_raw = load_dict(BASE / "route53" / "zones.json")
    for zone in r53_zones_raw.get("HostedZones", []):
        zone_id = zone.get("Id","").split("/")[-1]
        priv    = zone.get("Config",{}).get("PrivateZone", False)
        records_raw = load_dict(BASE / "route53" / f"zone_{zone_id}_records.json")
        rec_count   = len(records_raw.get("ResourceRecordSets", []))
        rec(profile, "CDN & Messaging", "Route53 Hosted Zone",
            zone_id, zone.get("Name","").rstrip("."),
            "private" if priv else "public",
            f"{rec_count} records")

    # -- SNS -------------------------------------------------------------------
    sns_raw = load_dict(BASE / "messaging" / "sns_topics.json")
    for topic in sns_raw.get("Topics", []):
        arn  = topic.get("TopicArn","")
        name = arn.split(":")[-1] if arn else ""
        rec(profile, "CDN & Messaging", "SNS Topic",
            arn, name)

    # -- SQS -------------------------------------------------------------------
    sqs_raw = load_dict(BASE / "messaging" / "sqs_queues.json")
    for url in sqs_raw.get("QueueUrls", []):
        name = url.rstrip("/").split("/")[-1]
        rec(profile, "CDN & Messaging", "SQS Queue",
            url, name,
            "fifo" if name.endswith(".fifo") else "standard")

    # -- Secrets ---------------------------------------------------------------
    sm_raw = load_dict(BASE / "secrets" / "secrets_manager.json")
    for s in sm_raw.get("SecretList", []):
        rec(profile, "Secrets & Config", "Secrets Manager Secret",
            s.get("ARN",""), s.get("Name",""),
            s.get("Description",""))

    ssm_raw = load_dict(BASE / "secrets" / "ssm_parameters.json")
    for p in ssm_raw.get("Parameters", []):
        rec(profile, "Secrets & Config", "SSM Parameter",
            p.get("Name",""), p.get("Name",""),
            p.get("Type",""),
            p.get("Tier",""))

    # -- Backup ----------------------------------------------------------------
    vaults_raw = load_dict(BASE / "backup" / "vaults.json")
    for v in vaults_raw.get("BackupVaultList", []):
        rec(profile, "Backup & Compliance", "Backup Vault",
            v.get("BackupVaultName",""), v.get("BackupVaultName",""),
            f"recovery points:{v.get('NumberOfRecoveryPoints','')}")

    plans_raw = load_dict(BASE / "backup" / "plans.json")
    for p in plans_raw.get("BackupPlansList", []):
        rec(profile, "Backup & Compliance", "Backup Plan",
            p.get("BackupPlanId",""), p.get("BackupPlanName",""))

    dlm_raw = load_dict(BASE / "backup" / "dlm_policies.json")
    for p in dlm_raw.get("Policies", []):
        rec(profile, "Backup & Compliance", "DLM Lifecycle Policy",
            p.get("PolicyId",""), p.get("Description",""),
            p.get("State",""))

    # -- ACM -------------------------------------------------------------------
    for f in (sorted((BASE / "acm").glob("cert_*_detail.json")) if (BASE / "acm").exists() else []):
        cert = load_dict(f).get("Certificate", {})
        if cert:
            rec(profile, "Identity", "ACM Certificate",
                cert.get("CertificateArn",""), cert.get("DomainName",""),
                cert.get("Status",""),
                cert.get("Type",""))

    # -- WAF -------------------------------------------------------------------
    for f in (sorted((BASE / "waf").glob("acl_*_regional_detail.json")) +
              sorted((BASE / "waf").glob("acl_*_cloudfront_detail.json"))) if (BASE / "waf").exists() else []:
        acl = load_dict(f).get("WebACL", {})
        if acl:
            scope = "CLOUDFRONT" if "cloudfront" in f.name else "REGIONAL"
            rec(profile, "Networking", "WAF Web ACL",
                acl.get("Id",""), acl.get("Name",""),
                scope,
                f"{len(acl.get('Rules', []))} rules")

    for f in (sorted((BASE / "waf").glob("ipset_*_regional_detail.json")) if (BASE / "waf").exists() else []):
        ip_set = load_dict(f).get("IPSet", {})
        if ip_set:
            rec(profile, "Networking", "WAF IP Set",
                ip_set.get("Id",""), ip_set.get("Name",""),
                ip_set.get("IPAddressVersion",""),
                f"{len(ip_set.get('Addresses', []))} addresses")

    # -- ElastiCache -----------------------------------------------------------
    for v in load(BASE / "elasticache" / "replication_groups.json"):
        rec(profile, "Database", "ElastiCache Replication Group",
            v.get("id",""), v.get("id",""),
            v.get("node_type",""),
            f"{v.get('engine_version','')} / {v.get('num_clusters','')} clusters")

    for v in load(BASE / "elasticache" / "clusters.json"):
        rec(profile, "Database", "ElastiCache Cluster",
            v.get("id",""), v.get("id",""),
            f"{v.get('engine','')} {v.get('engine_version','')}",
            f"{v.get('node_type','')} / {v.get('num_nodes','')} nodes")

    # -- CloudWatch ------------------------------------------------------------
    for v in load(BASE / "cloudwatch" / "alarms.json"):
        rec(profile, "Observability", "CloudWatch Alarm",
            v.get("name",""), v.get("name",""),
            f"{v.get('namespace','')}/{v.get('metric','')}",
            v.get("comparison",""))

    for v in load(BASE / "cloudwatch" / "log_groups.json"):
        retention = v.get("retention")
        rec(profile, "Observability", "CloudWatch Log Group",
            v.get("name",""), v.get("name",""),
            f"retention: {retention} days" if retention else "retention: never expires")

# ── CSV export ────────────────────────────────────────────────────────────────

csv_path = REPORT / "resources.csv"
with csv_path.open("w", newline="", encoding="utf-8") as fh:
    writer = csv.DictWriter(fh, fieldnames=["profile","group","resource_type","id","name","detail","extra"])
    writer.writeheader()
    writer.writerows(all_resources)
print(f"[RPT] CSV  → {csv_path}  ({len(all_resources)} rows)")

# ── HTML helpers ─────────────────────────────────────────────────────────────

def h(s):
    return html.escape(str(s)) if s else ""

def count_badge(n):
    if n == 0:
        return '<span class="badge zero">0</span>'
    return f'<span class="badge">{n}</span>'

def build_topology_html(profile, BASE):
    """Build a collapsible topology/relationship view for a profile."""
    vpcs           = load(BASE / "vpc" / "vpcs.json")
    subnets        = load(BASE / "vpc" / "subnets.json")
    igws           = load(BASE / "vpc" / "igws.json")
    nat_gws        = load(BASE / "vpc" / "nat_gateways.json")
    eips           = load(BASE / "vpc" / "eips.json")
    sgs            = load(BASE / "sg"  / "security_groups.json")
    volumes        = load(BASE / "ec2" / "volumes.json")
    amis_list      = load(BASE / "ec2" / "amis.json")
    functions      = load(BASE / "lambda" / "functions.json")
    rds_instances  = load(BASE / "rds"    / "instances.json")
    rds_clusters   = load(BASE / "rds"    / "clusters.json")

    instances = []
    for item in load(BASE / "ec2" / "instances.json"):
        if isinstance(item, list):
            instances.extend(item)
        elif isinstance(item, dict):
            instances.append(item)

    if not any([vpcs, instances, functions, rds_instances, rds_clusters,
                (BASE / "eks").exists() and list((BASE / "eks").glob("cluster_*_detail.json"))]):
        return ""

    ami_map_local    = {a.get("id",""):  a.get("name","") for a in amis_list}
    subnet_to_vpc    = {sn.get("id",""): sn.get("vpc","")    for sn in subnets}

    vols_by_inst     = {}
    for vol in volumes:
        iid = vol.get("instance","")
        if iid:
            vols_by_inst.setdefault(iid, []).append(vol)

    eips_by_inst     = {}
    for eip in eips:
        iid = eip.get("instance","")
        if iid:
            eips_by_inst.setdefault(iid, []).append(eip)

    subnets_by_vpc   = {}
    for sn in subnets:
        vid = sn.get("vpc","")
        if vid:
            subnets_by_vpc.setdefault(vid, []).append(sn)

    igws_by_vpc      = {}
    for igw in igws:
        vid = igw.get("vpc","")
        if vid:
            igws_by_vpc.setdefault(vid, []).append(igw)

    nat_by_vpc       = {}
    for nat in nat_gws:
        vid = nat.get("vpc","") or subnet_to_vpc.get(nat.get("subnet",""), "")
        if vid:
            nat_by_vpc.setdefault(vid, []).append(nat)

    sgs_by_vpc       = {}
    for sg in sgs:
        vid = sg.get("vpc","")
        if vid:
            sgs_by_vpc.setdefault(vid, []).append(sg)

    parts = ['<div class="topo-section"><h2 class="group-title">Resource Topology</h2>']

    # ── VPC ───────────────────────────────────────────────────────────────────
    if vpcs:
        parts.append('<p class="topo-group">VPC Topology</p>')
        for vpc in vpcs:
            vid   = vpc.get("id","")
            vname = vpc.get("name","") or vid
            vcidr = vpc.get("cidr","")
            is_def = vpc.get("default", False)
            sn_list = subnets_by_vpc.get(vid, [])
            ig_list = igws_by_vpc.get(vid, [])
            nt_list = nat_by_vpc.get(vid, [])
            sg_list = sgs_by_vpc.get(vid, [])

            kids = []
            for igw in ig_list:
                kids.append(f'<div class="topo-item"><span class="topo-type tc-net">IGW</span> {_res_link(profile, igw.get("id",""), igw.get("name","") or igw.get("id",""))}</div>')
            for nat in nt_list:
                kids.append(f'<div class="topo-item"><span class="topo-type tc-net">NAT</span> {_res_link(profile, nat.get("id",""), nat.get("name","") or nat.get("id",""))} <span class="muted">subnet:{_res_link(profile, nat.get("subnet",""))}</span></div>')
            az_map = {}
            for sn in sn_list:
                az_map.setdefault(sn.get("az",""), []).append(sn)
            for az, sns in sorted(az_map.items()):
                kids.append(f'<div class="topo-item"><span class="topo-type tc-compute">AZ {h(az)}</span>')
                for sn in sns:
                    kids.append(f'<div class="topo-item indent"><span class="topo-type tc-net">Subnet</span> {_res_link(profile, sn.get("id",""), sn.get("name","") or sn.get("id",""))} <span class="muted">{h(sn.get("cidr",""))}</span></div>')
                kids.append('</div>')
            for sg in sg_list[:5]:
                kids.append(f'<div class="topo-item"><span class="topo-type tc-sec">SG</span> {_res_link(profile, sg.get("id",""), sg.get("name",""))} <span class="muted">{h(str(sg.get("description",""))[:60])}</span></div>')
            if len(sg_list) > 5:
                kids.append(f'<div class="topo-item muted indent">… and {len(sg_list)-5} more security groups</div>')

            def_badge = ' <span class="badge-default">default</span>' if is_def else ''
            summary = (f'<span class="topo-type tc-net">VPC</span> {h(vname)}'
                       f' {_res_link(profile, vid, vid)}{def_badge}'
                       f' <span class="muted">{h(vcidr)}</span>'
                       f' <span class="muted">— {len(sn_list)} subnets, {len(sg_list)} SGs</span>')
            parts.append(f'<details class="topo-card"><summary>{summary}</summary>'
                         f'<div class="topo-children">{"".join(kids) or _no_links()}</div></details>')

    # ── EC2 ───────────────────────────────────────────────────────────────────
    if instances:
        parts.append('<p class="topo-group">EC2 Instance Topology</p>')
        for inst in instances:
            iid    = inst.get("id","")
            iname  = inst.get("name","") or iid
            itype  = inst.get("type","")
            state  = inst.get("state","")
            ami_id = inst.get("ami","") or inst.get("imageId","")
            kp     = inst.get("key_pair","") or inst.get("keyName","")
            vpc_id = inst.get("vpc","")   or inst.get("vpcId","")
            sn_id  = inst.get("subnet","") or inst.get("subnetId","")
            inst_sgs = inst.get("security_groups","") or []
            vols   = vols_by_inst.get(iid, [])
            inst_eips = eips_by_inst.get(iid, [])

            kids = []
            if ami_id:
                aname = ami_map_local.get(ami_id, ami_id)
                kids.append(f'<div class="topo-item"><span class="topo-type tc-compute">AMI</span> {_res_link(profile, ami_id, aname or ami_id)}</div>')
            if vpc_id or sn_id:
                kids.append(f'<div class="topo-item"><span class="topo-type tc-net">Network</span> VPC: {_res_link(profile, vpc_id)} → Subnet: {_res_link(profile, sn_id)}</div>')
            if kp:
                kids.append(f'<div class="topo-item"><span class="topo-type tc-id">Key Pair</span> {h(kp)}</div>')
            for vol in vols:
                enc = "encrypted" if vol.get("encrypted") else "unencrypted"
                kids.append(f'<div class="topo-item"><span class="topo-type tc-storage">EBS</span>'
                            f' {_res_link(profile, vol.get("id",""))} — {h(vol.get("size",""))} GiB {h(vol.get("type",""))}'
                            f' <span class="muted">({enc})</span></div>')
            for eip in inst_eips:
                kids.append(f'<div class="topo-item"><span class="topo-type tc-net">Elastic IP</span>'
                            f' {h(eip.get("ip",""))} {_res_link(profile, eip.get("alloc",""), eip.get("alloc",""))}</div>')
            if isinstance(inst_sgs, list):
                for sg_ref in inst_sgs[:4]:
                    sg_id   = sg_ref if isinstance(sg_ref, str) else sg_ref.get("GroupId","")
                    sg_name = "" if isinstance(sg_ref, str) else sg_ref.get("GroupName","")
                    kids.append(f'<div class="topo-item"><span class="topo-type tc-sec">SG</span> {_res_link(profile, sg_id, sg_name or sg_id)}</div>')
                if len(inst_sgs) > 4:
                    kids.append(f'<div class="topo-item muted indent">… and {len(inst_sgs)-4} more SGs</div>')

            sc  = "badge-run" if state == "running" else "badge-stop"
            summary = (f'<span class="topo-type tc-compute">EC2</span> {h(iname)}'
                       f' <span class="muted">{h(itype)}</span> <span class="{sc}">{h(state)}</span>')
            parts.append(f'<details class="topo-card"><summary>{summary}</summary>'
                         f'<div class="topo-children">{"".join(kids) or _no_links()}</div></details>')

    # ── EKS ───────────────────────────────────────────────────────────────────
    eks_dir = BASE / "eks"
    if eks_dir.exists():
        cluster_files = sorted(eks_dir.glob("cluster_*_detail.json"))
        if cluster_files:
            parts.append('<p class="topo-group">EKS Cluster Topology</p>')
            ng_by_cluster = {}
            for f in sorted(eks_dir.glob("nodegroup_*_detail.json")):
                ng = load_dict(f).get("nodegroup", {})
                if ng:
                    ng_by_cluster.setdefault(ng.get("clusterName",""), []).append(ng)
            fp_by_cluster = {}
            for f in sorted(eks_dir.glob("fargate_*_detail.json")):
                fp = load_dict(f).get("fargateProfile", {})
                if fp:
                    fp_by_cluster.setdefault(fp.get("clusterName",""), []).append(fp)

            for f in cluster_files:
                c = load_dict(f).get("cluster", {})
                if not c:
                    continue
                cname   = c.get("name","")
                version = c.get("version","")
                status  = c.get("status","")
                role    = c.get("roleArn","").split("/")[-1]
                vpc_cfg = c.get("resourcesVpcConfig", {})
                sn_ids  = vpc_cfg.get("subnetIds", [])
                sg_ids  = vpc_cfg.get("securityGroupIds", [])
                ngs     = ng_by_cluster.get(cname, [])
                fps     = fp_by_cluster.get(cname, [])

                kids = []
                if role:
                    kids.append(f'<div class="topo-item"><span class="topo-type tc-id">IAM Role</span> {h(role)}</div>')
                if sn_ids:
                    sn_links = " ".join(_res_link(profile, sid) for sid in sn_ids[:3])
                    kids.append(f'<div class="topo-item"><span class="topo-type tc-net">Subnets ({len(sn_ids)})</span>'
                                f' {sn_links}{" …" if len(sn_ids)>3 else ""}</div>')
                if sg_ids:
                    sg_links = " ".join(_res_link(profile, sgid) for sgid in sg_ids)
                    kids.append(f'<div class="topo-item"><span class="topo-type tc-sec">Security Groups</span>'
                                f' {sg_links}</div>')
                for ng in ngs:
                    sc2 = ng.get("scalingConfig", {})
                    ng_role = ng.get("nodeRole","").split("/")[-1]
                    kids.append(f'<div class="topo-item"><span class="topo-type tc-compute">Node Group</span>'
                                f' {h(ng.get("nodegroupName",""))}'
                                f' desired:{sc2.get("desiredSize","")} min:{sc2.get("minSize","")} max:{sc2.get("maxSize","")}'
                                f' <span class="muted">role:{h(ng_role)}</span></div>')
                for fp in fps:
                    kids.append(f'<div class="topo-item"><span class="topo-type tc-compute">Fargate</span>'
                                f' {h(fp.get("fargateProfileName",""))} <span class="muted">{h(fp.get("status",""))}</span></div>')

                sc = "badge-run" if status == "ACTIVE" else "badge-stop"
                summary = (f'<span class="topo-type tc-compute">EKS</span> {h(cname)}'
                           f' <span class="muted">v{h(version)}</span> <span class="{sc}">{h(status)}</span>')
                parts.append(f'<details class="topo-card"><summary>{summary}</summary>'
                             f'<div class="topo-children">{"".join(kids) or _no_links()}</div></details>')

    # ── Lambda ────────────────────────────────────────────────────────────────
    if functions:
        parts.append('<p class="topo-group">Lambda Function Topology</p>')
        for fn in functions:
            fname   = fn.get("name","")
            runtime = fn.get("runtime","")
            role    = fn.get("role","") or fn.get("Role","")
            role_n  = role.split("/")[-1] if role else ""
            vpc_cfg = fn.get("vpc_config",{}) or fn.get("VpcConfig",{}) or {}
            fn_sns  = vpc_cfg.get("SubnetIds",[]) or vpc_cfg.get("subnet_ids",[])
            fn_sgs  = vpc_cfg.get("SecurityGroupIds",[]) or vpc_cfg.get("sg_ids",[])

            kids = []
            if role_n:
                kids.append(f'<div class="topo-item"><span class="topo-type tc-id">IAM Role</span> {h(role_n)}</div>')
            if fn_sns:
                fn_sn_links = " ".join(_res_link(profile, sid) for sid in fn_sns[:3])
                kids.append(f'<div class="topo-item"><span class="topo-type tc-net">VPC Subnets ({len(fn_sns)})</span>'
                            f' {fn_sn_links}{" …" if len(fn_sns)>3 else ""}</div>')
            if fn_sgs:
                fn_sg_links = " ".join(_res_link(profile, sgid) for sgid in fn_sgs[:3])
                kids.append(f'<div class="topo-item"><span class="topo-type tc-sec">Security Groups</span>'
                            f' {fn_sg_links}{" …" if len(fn_sgs)>3 else ""}</div>')

            vpc_badge = ' <span class="badge-vpc">VPC</span>' if fn_sns else ''
            summary = (f'<span class="topo-type tc-lambda">λ Lambda</span> {h(fname)}'
                       f' <span class="muted">{h(runtime)}</span>{vpc_badge}')
            parts.append(f'<details class="topo-card"><summary>{summary}</summary>'
                         f'<div class="topo-children">{"".join(kids) or _no_links()}</div></details>')

    # ── RDS ───────────────────────────────────────────────────────────────────
    if rds_clusters or rds_instances:
        parts.append('<p class="topo-group">Database Topology</p>')
        insts_by_cluster = {}
        standalone       = []
        for inst in rds_instances:
            cid = inst.get("cluster","") or inst.get("DBClusterIdentifier","")
            if cid:
                insts_by_cluster.setdefault(cid, []).append(inst)
            else:
                standalone.append(inst)

        for cluster in rds_clusters:
            cid     = cluster.get("id","")
            engine  = cluster.get("engine","")
            eng_ver = cluster.get("engineVersion","")
            status  = cluster.get("status","")
            members = insts_by_cluster.get(cid, [])

            kids = []
            for m in members:
                role = "writer" if m.get("isClusterWriter") else "reader"
                kids.append(f'<div class="topo-item"><span class="topo-type tc-storage">{role}</span>'
                            f' {_res_link(profile, m.get("id",""))} <span class="muted">{h(m.get("class",""))}</span></div>')

            sc = "badge-run" if status == "available" else "badge-stop"
            summary = (f'<span class="topo-type tc-storage">Aurora</span> {h(cid)}'
                       f' <span class="muted">{h(engine)} {h(eng_ver)}</span>'
                       f' <span class="{sc}">{h(status)}</span>'
                       f' <span class="muted">— {len(members)} instance(s)</span>')
            parts.append(f'<details class="topo-card"><summary>{summary}</summary>'
                         f'<div class="topo-children">{"".join(kids) or _no_links()}</div></details>')

        for inst in standalone:
            iid      = inst.get("id","")
            engine   = inst.get("engine","")
            eng_ver  = inst.get("engineVersion","")
            cls      = inst.get("class","")
            enc      = inst.get("encrypted","")
            vpc_id   = inst.get("vpc","") or inst.get("VpcId","")
            sng      = inst.get("subnetGroup","") or inst.get("DBSubnetGroupName","")
            status   = inst.get("status","") or inst.get("DBInstanceStatus","")

            kids = []
            if vpc_id:
                kids.append(f'<div class="topo-item"><span class="topo-type tc-net">VPC</span> {_res_link(profile, vpc_id)}</div>')
            if sng:
                kids.append(f'<div class="topo-item"><span class="topo-type tc-net">Subnet Group</span> {_res_link(profile, sng, sng)}</div>')
            enc_label = "encrypted" if enc else "unencrypted"
            kids.append(f'<div class="topo-item"><span class="topo-type tc-sec">Encryption</span> {enc_label}</div>')

            sc = "badge-run" if status == "available" else "badge-stop"
            summary = (f'<span class="topo-type tc-storage">RDS</span> {h(iid)}'
                       f' <span class="muted">{h(engine)} {h(eng_ver)} · {h(cls)}</span>'
                       f' <span class="{sc}">{h(status)}</span>')
            parts.append(f'<details class="topo-card"><summary>{summary}</summary>'
                         f'<div class="topo-children">{"".join(kids) or _no_links()}</div></details>')

    parts.append('</div>')
    return "".join(parts)


def _no_links():
    return '<div class="topo-item muted">No linked resources found</div>'


def _anchor_id(profile, rid):
    """Sanitised HTML id for a resource table row."""
    return re.sub(r'[^a-zA-Z0-9_-]', '-', f"res-{profile}-{rid}")


def _res_link(profile, rid, text=None):
    """<a> that jumps to a resource's table row; falls back to plain text."""
    if not rid:
        return h(text or "")
    display = h(text if text is not None else rid)
    return f'<a class="id-link" href="#{_anchor_id(profile, rid)}">{display}</a>'


def section_table(rows, group_label):
    if not rows:
        return ""
    # Group by resource_type within this group
    types = {}
    for r in rows:
        types.setdefault(r["resource_type"], []).append(r)

    parts = []
    for rtype, items in sorted(types.items()):
        anchor = h(f"{rows[0]['profile']}_{rtype}").replace(" ","_")
        parts.append(f"""
<h3 id="{anchor}">{h(rtype)} <span class="count">({len(items)})</span></h3>
<table>
  <thead><tr><th>ID</th><th>Name</th><th>Detail</th><th>Extra</th></tr></thead>
  <tbody>
""")
        for item in items:
            row_id = _anchor_id(item['profile'], item['id'])
            parts.append(
                f"    <tr id='{row_id}'><td class='mono'>{h(item['id'])}</td>"
                f"<td>{h(item['name'])}</td>"
                f"<td>{h(item['detail'])}</td>"
                f"<td class='muted'>{h(item['extra'])}</td></tr>\n"
            )
        parts.append("  </tbody>\n</table>\n")
    return "".join(parts)

# ── Summary matrix ────────────────────────────────────────────────────────────

# resource_type → {profile → count}
all_types = sorted(set(r["resource_type"] for r in all_resources))
summary = {}
for r in all_resources:
    summary.setdefault(r["resource_type"], {}).setdefault(r["profile"], 0)
    summary[r["resource_type"]][r["profile"]] += 1

# ── Build HTML ────────────────────────────────────────────────────────────────

now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d %H:%M UTC")

summary_rows = []
for rtype in all_types:
    cells = "".join(
        f"<td class='num'>{count_badge(summary[rtype].get(p, 0))}</td>"
        for p in profiles
    )
    total = sum(summary[rtype].get(p, 0) for p in profiles)
    summary_rows.append(
        f"<tr><td>{h(rtype)}</td>{cells}<td class='num total'>{total}</td></tr>"
    )

# Per-profile detail sections
detail_sections = []
for profile, BASE_P in pairs:
    profile_rows = [r for r in all_resources if r["profile"] == profile]
    total        = len(profile_rows)
    groups       = {}
    for r in profile_rows:
        groups.setdefault(r["group"], []).append(r)

    topo_html  = build_topology_html(profile, BASE_P)

    group_html = ""
    for grp in ["Networking","Compute","Serverless","Storage","Database","Identity","CDN & Messaging","Secrets & Config","Backup & Compliance","Observability"]:
        g_rows = groups.get(grp, [])
        if not g_rows:
            continue
        group_html += f'<div class="group-block"><h2 class="group-title">{h(grp)}</h2>'
        group_html += section_table(g_rows, grp)
        group_html += '</div>'

    profile_slug  = re.sub(r'[^a-zA-Z0-9_-]', '-', profile)
    parts_display = profile.split("/", 1)
    header_title  = (f'<h1>{h(parts_display[0])}</h1>'
                     f'<span class="profile-region">{h(parts_display[1])}</span>'
                     if len(parts_display) == 2 else
                     f'<h1>{h(profile)}</h1>')
    detail_sections.append(f"""
<section id="profile-{profile_slug}">
  <div class="profile-header">
    {header_title}
    <span class="profile-total">{total} resources</span>
  </div>
  {topo_html}
  {group_html}
</section>
""")

def _profile_slug(p):
    return re.sub(r'[^a-zA-Z0-9_-]', '-', p)

def _profile_th(p):
    parts = p.split("/", 1)
    if len(parts) == 2:
        return f'<th>{h(parts[0])}<br><span style="font-weight:400;font-size:11px;color:#93c5fd">{h(parts[1])}</span></th>'
    return f'<th>{h(p)}</th>'

profile_header_cells = "".join(_profile_th(p) for p in profiles)
totals_row = "".join(
    f"<td class='num total'>{sum(summary.get(rt,{}).get(p,0) for rt in all_types)}</td>"
    for p in profiles
)
grand_total = len(all_resources)

def _nav_label(p):
    parts = p.split("/", 1)
    return f'{h(parts[0])}<span class="nav-region"> {h(parts[1])}</span>' if len(parts)==2 else h(p)

nav_links = "".join(
    f'<a href="#profile-{_profile_slug(p)}">{_nav_label(p)}</a>' for p in profiles
)

HTML = f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>AWS Resource Reconciliation Report</title>
<style>
  *, *::before, *::after {{ box-sizing: border-box; margin: 0; padding: 0; }}
  body {{ font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
         font-size: 14px; color: #1a1a2e; background: #f4f6fb; }}

  /* ── Top bar ── */
  .topbar {{ background: #1a1a2e; color: #e0e6ff; padding: 14px 32px;
             display: flex; align-items: center; justify-content: space-between;
             position: sticky; top: 0; z-index: 100; box-shadow: 0 2px 8px rgba(0,0,0,.4); }}
  .topbar h1 {{ font-size: 18px; font-weight: 600; letter-spacing: .3px; }}
  .topbar .meta {{ font-size: 12px; color: #8899cc; }}
  .topbar nav a {{ color: #7eb8f7; text-decoration: none; margin-left: 18px;
                   font-size: 13px; padding: 4px 10px; border-radius: 4px;
                   transition: background .15s; }}
  .topbar nav a:hover {{ background: rgba(255,255,255,.1); }}

  /* ── Page shell ── */
  .page {{ max-width: 1300px; margin: 0 auto; padding: 28px 24px 60px; }}

  /* ── Summary card ── */
  .card {{ background: #fff; border-radius: 10px; box-shadow: 0 1px 4px rgba(0,0,0,.08);
           padding: 24px 28px; margin-bottom: 32px; }}
  .card h2 {{ font-size: 16px; font-weight: 600; margin-bottom: 16px; color: #1a1a2e; }}

  /* ── Summary table ── */
  .summary-table {{ width: 100%; border-collapse: collapse; font-size: 13px; }}
  .summary-table th {{ background: #1a1a2e; color: #e0e6ff; padding: 9px 14px;
                       text-align: left; font-weight: 500; white-space: nowrap; }}
  .summary-table td {{ padding: 7px 14px; border-bottom: 1px solid #eef0f6; }}
  .summary-table tr:hover td {{ background: #f7f9ff; }}
  .summary-table .num {{ text-align: right; }}
  .summary-table .total {{ font-weight: 600; }}

  /* ── Badges ── */
  .badge {{ display: inline-block; min-width: 28px; text-align: center;
            background: #2563eb; color: #fff; border-radius: 12px;
            padding: 1px 7px; font-size: 11px; font-weight: 600; }}
  .badge.zero {{ background: #d1d5db; color: #6b7280; }}

  /* ── Profile section ── */
  section {{ margin-bottom: 48px; }}
  .profile-header {{ display: flex; align-items: baseline; gap: 14px; margin-bottom: 20px;
                     padding-bottom: 10px; border-bottom: 3px solid #2563eb; }}
  .profile-header h1 {{ font-size: 22px; font-weight: 700; color: #1a1a2e; }}
  .profile-region {{ font-size: 13px; font-weight: 500; color: #2563eb;
                    background: #eff6ff; padding: 3px 10px; border-radius: 12px; }}
  .profile-total {{ font-size: 13px; color: #6b7280; background: #e9ecf4;
                    padding: 3px 10px; border-radius: 12px; }}
  .nav-region {{ font-size: 11px; color: #93c5fd; }}

  /* ── Group block ── */
  .group-block {{ margin-bottom: 28px; }}
  .group-title {{ font-size: 15px; font-weight: 600; color: #1e40af; margin: 18px 0 10px;
                  padding-left: 10px; border-left: 4px solid #2563eb; }}

  /* ── Resource tables ── */
  h3 {{ font-size: 13px; font-weight: 600; color: #374151; margin: 14px 0 6px; }}
  .count {{ font-weight: 400; color: #6b7280; }}
  table {{ width: 100%; border-collapse: collapse; background: #fff;
           border-radius: 8px; overflow: hidden;
           box-shadow: 0 1px 3px rgba(0,0,0,.07); margin-bottom: 16px; }}
  thead th {{ background: #f1f5fd; color: #374151; padding: 8px 12px;
              text-align: left; font-size: 12px; font-weight: 600;
              text-transform: uppercase; letter-spacing: .4px; border-bottom: 1px solid #dde3f0; }}
  tbody td {{ padding: 7px 12px; border-bottom: 1px solid #f0f2f8;
              font-size: 13px; vertical-align: top; }}
  tbody tr:last-child td {{ border-bottom: none; }}
  tbody tr:hover td {{ background: #f7f9ff; }}
  .mono {{ font-family: "SFMono-Regular", Consolas, monospace; font-size: 12px; color: #4b5563; }}
  .muted {{ color: #9ca3af; }}

  /* ── Topology section ── */
  .topo-section {{ margin-bottom: 32px; }}
  .topo-group {{ font-size: 12px; font-weight: 700; letter-spacing: .5px; text-transform: uppercase;
                color: #6b7280; margin: 20px 0 6px; }}
  details.topo-card {{ background: #fff; border: 1px solid #e5e7eb; border-radius: 8px;
                       margin-bottom: 5px; box-shadow: 0 1px 2px rgba(0,0,0,.04); }}
  details.topo-card > summary {{ cursor: pointer; padding: 9px 14px; list-style: none;
                                 display: flex; align-items: center; gap: 8px;
                                 font-size: 13px; user-select: none; }}
  details.topo-card > summary::-webkit-details-marker {{ display: none; }}
  details.topo-card > summary::before {{ content: "▶"; font-size: 9px; color: #9ca3af;
                                          transition: transform .15s; flex-shrink: 0; margin-right: 2px; }}
  details.topo-card[open] > summary::before {{ transform: rotate(90deg); }}
  details.topo-card > summary:hover {{ background: #f7f9ff; border-radius: 7px; }}
  .topo-children {{ padding: 4px 14px 10px 40px; border-top: 1px solid #f0f2f8; }}
  .topo-item {{ padding: 3px 0; font-size: 12px; color: #374151;
               display: flex; align-items: baseline; gap: 6px; flex-wrap: wrap; }}
  .topo-item.indent {{ margin-left: 18px; }}
  .topo-type {{ font-size: 10px; font-weight: 700; letter-spacing: .3px; text-transform: uppercase;
               padding: 1px 6px; border-radius: 4px; white-space: nowrap; flex-shrink: 0; }}
  .tc-net     {{ background: #eff6ff; color: #1d4ed8; }}
  .tc-compute {{ background: #f0fdf4; color: #166534; }}
  .tc-storage {{ background: #fef3c7; color: #92400e; }}
  .tc-sec     {{ background: #fdf4ff; color: #7e22ce; }}
  .tc-id      {{ background: #fff1f2; color: #9f1239; }}
  .tc-lambda  {{ background: #f0f9ff; color: #0369a1; }}
  .badge-run     {{ font-size: 10px; font-weight: 700; background: #dcfce7; color: #166534;
                   padding: 1px 6px; border-radius: 4px; }}
  .badge-stop    {{ font-size: 10px; font-weight: 700; background: #fee2e2; color: #991b1b;
                   padding: 1px 6px; border-radius: 4px; }}
  .badge-vpc     {{ font-size: 10px; font-weight: 700; background: #fef3c7; color: #92400e;
                   padding: 1px 6px; border-radius: 4px; }}
  .badge-default {{ font-size: 10px; font-weight: 600; background: #f3f4f6; color: #6b7280;
                   padding: 1px 6px; border-radius: 4px; }}
  a.id-link {{ color: #2563eb; text-decoration: none; font-family: "SFMono-Regular", Consolas, monospace;
              font-size: 12px; border-bottom: 1px dashed #93c5fd; }}
  a.id-link:hover {{ color: #1d4ed8; border-bottom-style: solid; background: #eff6ff;
                    border-radius: 2px; padding: 0 2px; }}

  /* ── Footer ── */
  .footer {{ text-align: center; padding: 24px; font-size: 12px; color: #9ca3af; }}
</style>
</head>
<body>

<div class="topbar">
  <div>
    <h1>AWS Resource Reconciliation Report</h1>
    <div class="meta">Generated {now} &nbsp;|&nbsp; {len(profiles)} profile(s) &nbsp;|&nbsp; {grand_total} total resources</div>
  </div>
  <nav>{nav_links}</nav>
</div>

<div class="page">

  <!-- Summary matrix -->
  <div class="card">
    <h2>Resource Summary — All Profiles</h2>
    <table class="summary-table">
      <thead>
        <tr>
          <th>Resource Type</th>
          {profile_header_cells}
          <th>Total</th>
        </tr>
      </thead>
      <tbody>
        {"".join(summary_rows)}
        <tr style="background:#f8f9ff; font-weight:600;">
          <td>TOTAL</td>
          {totals_row}
          <td class="num total">{grand_total}</td>
        </tr>
      </tbody>
    </table>
  </div>

  <!-- Per-profile detail -->
  {"".join(detail_sections)}

</div>

<div class="footer">
  AWS Terraform Ingestion Toolkit &nbsp;·&nbsp; {now}
</div>

</body>
</html>
"""

html_path = REPORT / "report.html"
html_path.write_text(HTML, encoding="utf-8")
print(f"[RPT] HTML → {html_path}")
print(f"[RPT] Done. {grand_total} resources across {len(profiles)} profile(s).")
