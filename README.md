# AWS Terraform Ingestion Toolkit

Turn an existing AWS account into Terraform — in one command.

The toolkit discovers your live infrastructure, saves a raw JSON snapshot of every resource, then generates ready-to-use `.tf` files and a reconciliation report. Use it to bring existing infrastructure under Terraform management, or as a starting point for deploying the same stack to a new region.

Works on **Windows** (`.bat`) and **macOS / Linux** (`.sh`). Both sets of scripts are functionally identical.

---

## How it works

```
1. Ingestion   → AWS CLI queries save raw JSON to  imported/<profile>/<region>/
2. Generation  → Python reads that JSON and writes  generated/<profile>/<region>/*.tf
3. Report      → Python reads that JSON and writes  report/report.html + resources.csv
```

All three steps are fully decoupled. You can re-run generation or the report at any time without hitting AWS again — useful when iterating on `generate_resources.py`.

---

## Quick start

**Prerequisites:** AWS CLI v2, Terraform 1.5+, Python 3

```bash
# macOS / Linux — make scripts executable once
chmod +x unix/*.sh

# Run the full pipeline (prompts for profile and region)
./unix/09_ingest_all.sh
```

```bat
REM Windows
windows\09_ingest_all.bat
```

That's it. When it finishes you'll have:
- Terraform files in `generated/<profile>/<region>/`
- A visual inventory report at `report/report.html`

---

## Running options

### Full pipeline

```bash
./unix/09_ingest_all.sh                        # prompts for profile and region
./unix/09_ingest_all.sh prod                   # single named profile
./unix/09_ingest_all.sh prod staging dev       # multiple profiles in one run
```

Set `AWS_DEFAULT_REGION` before running to skip the region prompt. When multiple profiles are given, each runs independently — a failure on one does not stop the others.

### Re-run generation only (no AWS calls)

Useful when you've edited `generate_resources.py` and want to see the output without re-ingesting.

```bash
export AWS_PROFILE=prod AWS_DEFAULT_REGION=eu-west-1
./unix/08_generate_imports.sh
```

### Re-run the report only

```bash
./unix/17_generate_report.sh                   # all discovered profiles
./unix/17_generate_report.sh prod staging      # specific profiles
```

### Run a single ingestion script

Each script is self-contained and can be run on its own. `AWS_PROFILE` defaults to `default` if not set.

```bash
export AWS_PROFILE=prod AWS_DEFAULT_REGION=eu-west-1
./unix/02_ingest_ec2.sh
```

---

## What gets discovered

| Area | Resources |
|------|-----------|
| **Networking** | VPCs, Subnets, Route Tables, Internet Gateways, NAT Gateways, Elastic IPs, VPC Peering, WAF Web ACLs & IP Sets |
| **Compute** | EC2 Instances, EBS Volumes & Snapshots, AMIs, Key Pairs, Launch Templates, Auto Scaling Groups, EKS Clusters / Node Groups / Fargate Profiles / Add-ons |
| **Load Balancing** | Application & Network Load Balancers, Listeners, Target Groups, Classic ELBs |
| **Serverless** | Lambda Functions, Layers, Event Source Mappings |
| **Storage** | S3 Buckets (versioning, encryption, public access, lifecycle, CORS, website, policy, logging) |
| **Database** | RDS Instances, Aurora Clusters, Subnet Groups, Parameter Groups, Option Groups, Proxies, ElastiCache Redis Replication Groups, Memcached Clusters |
| **Identity & Access** | IAM Users, Groups, Roles (with trust policies), Custom Policies, Instance Profiles, OIDC & SAML Providers, KMS Customer-Managed Keys |
| **Certificates** | ACM Certificates (domain, SANs, validation method) |
| **CDN & DNS** | CloudFront Distributions, Origin Access Identities, Cache Policies, Route53 Hosted Zones & Records, Health Checks, Resolver Rules & Endpoints |
| **Messaging** | SNS Topics, SQS Queues |
| **Secrets & Config** | Secrets Manager (metadata only — values never fetched), SSM Parameter Store (metadata only) |
| **Observability** | CloudWatch Metric Alarms, CloudWatch Log Groups |
| **Backup & Compliance** | AWS Backup Vaults, Plans, DLM Lifecycle Policies |

> **Secrets note:** secret values and SSM parameter values are intentionally never fetched. The generated Terraform contains only metadata; populate values separately after apply.

---

## Output

All output is scoped by profile and region so multiple accounts never overwrite each other.

```
imported/<profile>/<region>/     Raw JSON inventory (gitignored)
generated/<profile>/<region>/    Terraform HCL files (gitignored)
report/                          HTML report and CSV export (gitignored)
```

The generated folder contains one `.tf` file per service area, plus:

| File | Purpose |
|------|---------|
| `provider.tf` | AWS provider block using `var.region` and `var.profile` |
| `variables.tf` | Region, profile, AMI map, availability zones |
| `import_block.tf` | Terraform 1.5+ `import {}` blocks for the source region |
| `import_commands.sh` | Classic `terraform import` commands (pre-1.5 fallback) |
| `policies/` | IAM trust policy JSON files referenced by `iam.tf` |

---

## Using the generated Terraform

### Importing existing resources (same region)

```bash
cd generated/<profile>/<region>
terraform init
terraform plan     # previews what will be imported
terraform apply    # commits the imports into state
```

On Terraform 1.7+, you can also auto-generate resource config from scratch:

```bash
terraform plan -generate-config-out=auto_generated.tf
```

### Deploying to a new region

1. Edit `variables.tf` — set the target region, populate `ami_map` with region-specific AMI IDs, update `availability_zones`
2. Delete `import_block.tf` — it references source-region resource IDs and is not needed for a fresh deploy
3. Search for `# NOTE:` comments across the generated files — these mark values that need updating for a new region or account (role ARNs, passwords, bucket names, certificate ARNs, etc.)
4. Run `terraform init && terraform plan && terraform apply`

---

## Reconciliation report

After every full pipeline run, `report/report.html` is automatically generated. Open it in any browser — no server needed.

The report includes:
- **Summary matrix** — resource counts per type, side-by-side across all discovered profiles
- **Per-profile inventory** — every resource organised into groups with ID, name, and key attributes
- **Topology view** — collapsible cards showing relationships (VPC → subnets → instances, EKS cluster → node groups, Aurora cluster → members, etc.)

You can also export `report/resources.csv` and open it in Excel or Google Sheets.

---

## AWS permissions required

Read-only access is sufficient. Attach a policy with these actions:

```json
{
  "Effect": "Allow",
  "Action": [
    "ec2:Describe*",
    "autoscaling:Describe*",
    "elasticloadbalancing:Describe*",
    "s3:ListAllMyBuckets", "s3:GetBucket*", "s3:GetPublicAccessBlock",
    "iam:List*", "iam:Get*",
    "rds:Describe*",
    "lambda:List*", "lambda:Get*",
    "eks:List*", "eks:Describe*",
    "cloudfront:List*", "cloudfront:Get*",
    "route53:List*", "route53:Get*", "route53resolver:List*",
    "sns:List*", "sns:Get*",
    "sqs:List*", "sqs:Get*",
    "secretsmanager:ListSecrets", "secretsmanager:DescribeSecret",
    "ssm:DescribeParameters",
    "kms:ListKeys", "kms:DescribeKey", "kms:GetKeyPolicy", "kms:ListAliases", "kms:ListResourceTags",
    "backup:List*", "backup:Get*",
    "dlm:GetLifecyclePolicies", "dlm:GetLifecyclePolicy",
    "acm:ListCertificates", "acm:DescribeCertificate",
    "wafv2:ListWebACLs", "wafv2:GetWebACL", "wafv2:ListIPSets", "wafv2:GetIPSet",
    "elasticache:Describe*",
    "cloudwatch:DescribeAlarms",
    "logs:DescribeLogGroups",
    "sts:GetCallerIdentity"
  ],
  "Resource": "*"
}
```

---

## Installation

### Prerequisites

| Tool | Minimum version | Download |
|------|----------------|---------|
| AWS CLI | v2 | https://aws.amazon.com/cli/ |
| Terraform | 1.5 (1.7+ recommended) | https://developer.hashicorp.com/terraform/downloads |
| Python | 3.x | https://www.python.org/downloads/ |

### 1. Install and configure the AWS CLI

```bash
aws configure                            # default profile
aws configure --profile mycompany-prod  # named profile
```

Verify it's working:
```bash
aws sts get-caller-identity
```

### 2. Set your target region

```bash
# macOS / Linux
export AWS_DEFAULT_REGION=eu-west-1

# Windows (PowerShell)
$env:AWS_DEFAULT_REGION = "eu-west-1"

# Windows (Command Prompt)
set AWS_DEFAULT_REGION=eu-west-1
```

If you skip this step, the pipeline will prompt you at runtime and default to `us-east-1`.

### 3. Make scripts executable (macOS / Linux only)

```bash
chmod +x unix/*.sh
```

This only needs to be done once after cloning the repository.

### 4. Run

```bash
./unix/09_ingest_all.sh prod       # macOS / Linux
windows\09_ingest_all.bat prod     # Windows
```

The pipeline automatically verifies your credentials, checks that all required tools are installed, and creates the output directory structure before any AWS calls are made.

---

## Tips

**Multiple accounts at once**
```bash
./unix/09_ingest_all.sh prod staging dev
# or
export AWS_PROFILES="prod,staging,dev"
./unix/09_ingest_all.sh
```

**WAF and CloudFront scope**
CloudFront-scoped WAF Web ACLs are global resources that must be queried from `us-east-1`. The WAF ingestion script (`19_ingest_waf`) always fetches CloudFront-scope ACLs from `us-east-1` regardless of your active region.

**WAF rules**
`waf.tf` generates Web ACL skeletons with the default action and visibility config. Rules are intentionally omitted because their structure varies significantly. After importing, run:
```bash
terraform plan -generate-config-out=waf_rules.tf
```

**State isolation per region**
```bash
terraform workspace new eu-west-1
terraform apply
```

**Excluding AWS-managed resources**
Default VPCs, AWS service-linked roles, AWS-managed KMS keys, and default ElastiCache parameter groups are either skipped automatically or easy to identify and remove from the generated files before applying.
