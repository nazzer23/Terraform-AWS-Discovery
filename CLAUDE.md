# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## README maintenance

**Keep `README.md` in sync with code changes.** Any time functionality is added, removed, or changed — new ingestion scripts, new resource types in the generator, new `.tf` output files, changed workflows — update README.md to reflect it. Specifically:

- The "What gets discovered" table lists every supported service; add a row when a new ingestion script is added
- The "Output" file table lists every generated `.tf` file; update it when new ones are added
- The "AWS permissions required" block must include every IAM action the ingestion scripts use
- The "Tips" section should cover any non-obvious behaviour introduced by new services

## What this tool does

Discovers existing AWS resources via the AWS CLI, saves raw inventory as JSON under `imported/`, then generates ready-to-use Terraform HCL files under `generated/`. Both directories are gitignored and fully regenerated on every run.

Two workflows are supported:
- **Import into state** — bring existing infrastructure under Terraform management in the same region (uses `import_block.tf` / `import_commands.sh`)
- **Deploy to a new region** — use the generated `.tf` files as a starting point, update region-specific values, remove `import_block.tf`, then apply

## Commands

### Run the full pipeline (ingestion + generation + report)

**Windows**
```bat
windows\09_ingest_all.bat                         # prompts for profile and region
windows\09_ingest_all.bat prod                    # single profile
windows\09_ingest_all.bat prod staging dev        # multiple profiles
```

**macOS / Linux**
```bash
chmod +x unix/*.sh      # first time only
./unix/09_ingest_all.sh
./unix/09_ingest_all.sh prod
./unix/09_ingest_all.sh prod staging dev
```

Set `AWS_DEFAULT_REGION` before running to skip the region prompt.

### Re-run generation without re-ingesting

```bat
set AWS_PROFILE=prod && set AWS_DEFAULT_REGION=eu-west-1 && windows\08_generate_imports.bat
```
```bash
export AWS_PROFILE=prod AWS_DEFAULT_REGION=eu-west-1 && ./unix/08_generate_imports.sh
```

This is the fast path when iterating on `generate_resources.py` — it only reads `imported/` and makes no AWS API calls.

### Generate reconciliation report

```bat
windows\17_generate_report.bat
windows\17_generate_report.bat prod staging
```
```bash
./unix/17_generate_report.sh
./unix/17_generate_report.sh prod staging
```

Outputs `report/report.html` and `report/resources.csv` (both gitignored).

### Run a single ingestion script

```bat
set AWS_PROFILE=prod && set AWS_DEFAULT_REGION=eu-west-1 && windows\01_ingest_vpc.bat
```

Each script is self-contained; `AWS_PROFILE` defaults to `default` if unset.

### Call the generator directly

```bash
python generate_resources.py <profile> <region>
python generate_report.py [profile1 profile2 ...]   # omit args to auto-discover all profiles
```

## Architecture

### Pipeline stages

```
00_setup       → clears + recreates  imported/<profile>/<region>/  and  generated/<profile>/<region>/
01–07, 10–16   → ingestion scripts, each writes JSON into imported/<profile>/<region>/<service>/
08_generate    → calls generate_resources.py, reads imported/ and writes generated/
17_report      → calls generate_report.py, reads imported/ and writes report/
```

`09_ingest_all` runs 00→16 then 08 in order for each profile, then runs 17. A failure on one profile does not abort subsequent profiles.

### Output path scoping

All output is under `imported/<profile>/<region>/` and `generated/<profile>/<region>/`. The region subdirectory means a single profile can hold ingestion data from multiple regions side-by-side without conflicts. `00_setup` wipes both trees at the start of each run.

### generate_resources.py — key internals

The generator is a single-file script with no external dependencies. Its flow:

1. **Load** — reads JSON from `imported/<profile>/<region>/` using `load()` (returns list) or `load_dict()` (returns dict); missing files return empty without error.
2. **Build reference maps** — `vpc_ref`, `subnet_ref`, `eip_ref`, `sg_ref` map raw AWS IDs to sanitised Terraform resource names (via `safe()`). `vpc_id_ref()` / `subnet_id_ref()` emit cross-resource references (`aws_vpc.name.id`) rather than hardcoded ID strings wherever the resource was discovered in the same run.
3. **Emit HCL** — one section per service, building lists of HCL strings that are joined and written by `write_file()`.
4. **Track imports** — every call to `add(resource_type, name, aws_id)` appends to both `cmds` (classic `terraform import` commands) and `blocks` (Terraform 1.5+ `import {}` blocks). The function deduplicates Terraform labels by appending a numeric suffix.
5. **Write** — all `.tf` files plus `import_block.tf` and `import_commands.sh` are written in one pass at the end.
6. **IAM trust policies** — copied from `imported/<profile>/<region>/iam/role_<name>_trust.json` into `generated/<profile>/<region>/policies/` and referenced with `file(...)` in `iam.tf`.

Resources with per-item detail files (EKS clusters/node groups/fargate, CloudFront distributions, KMS keys, Route53 record sets) are loaded by globbing, not from a single list file.

EC2 instances are nested inside reservation objects; the generator flattens them with a list comprehension.

### generate_report.py — key internals

Reads the same `imported/` trees and builds two outputs:

- **CSV** — flat rows: `profile, group, resource_type, id, name, detail, extra`
- **HTML** — self-contained, no external dependencies; includes a summary matrix (resource counts per type × profile), per-profile detail tables, and collapsible topology cards (VPC → subnets/SGs, EC2 → EBS/EIPs/SGs, EKS cluster → node groups/fargate, Lambda → VPC config, Aurora cluster → member instances)

Profile discovery: if no args are given, the script walks `imported/` looking for `<profile>/<region>` subdirectories matched against `[a-z]+-...-\d+`; plain profile directories without a region subdirectory are also accepted.

### Cross-platform parity

Every ingestion step has an identical `.bat` (Windows) and `.sh` (Unix) counterpart. Both sets anchor to the repo root at startup (`cd /d "%~dp0\.."` / `cd "$(dirname "$0")/.."`) so paths resolve correctly regardless of the calling directory.

### Gitignored outputs

`imported/`, `generated/`, and `report/` are all gitignored. Python cache dirs (`.venv/`, `__pycache__/`) and Terraform working files (`.terraform/`, `*.tfstate`, `*.tfplan`) are also excluded.

## Key `# NOTE:` comments in generated files

The generator embeds `# NOTE:` markers at known manual-intervention points. When working with generated files, grep for these before applying to a new region:

- `ec2.tf` — AMI IDs are region-specific; populate `var.ami_map` and add `vpc_security_group_ids`
- `elb.tf` — ALBs with no discovered security groups emit a `# NOTE:` placeholder; Classic ELBs with no listeners default to an HTTP:80 stub; listener `certificate_arn` values are account-specific
- `acm.tf` — `IMPORTED` and `PRIVATE` certificate types emit file path placeholders for `private_key` and `certificate_body` since ACM never exposes private key material
- `waf.tf` — `aws_wafv2_web_acl` rule blocks are intentionally omitted; import the resource first then use `terraform plan -generate-config-out=waf_rules.tf` to scaffold them; CloudFront-scope ACLs are always queried from us-east-1 regardless of active region
- `elasticache.tf` — `subnet_group_name` and `security_group_ids` must be added to replication groups and Memcached clusters before apply; default parameter groups (name starts with `default.`) are skipped
- `cloudwatch.tf` — log groups with no retention policy emit no `retention_in_days` (logs never expire); alarm `alarm_actions` and `ok_actions` contain raw ARNs which may be account/region-specific
- `lambda.tf`, `eks.tf`, `backup.tf` — role ARNs contain account ID and region
- `rds.tf` — `password`, `db_subnet_group_name`, `vpc_security_group_ids` must be set before apply
- `s3.tf` — bucket names are globally unique; rename if the target account already has them
- `secrets.tf` — secret and SSM parameter values are intentionally omitted; set them post-apply
- `kms.tf` — key policies are stored in `imported/` and not automatically attached; review and wire up if needed
- `vpc.tf` — NAT gateway `allocation_id` is left as a `# TODO` comment; resolve to the matching `aws_eip`
