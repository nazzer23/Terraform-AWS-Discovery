#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
# ============================================================
#  04_ingest_iam.sh  -  Ingest IAM Users, Groups, Roles,
#                        Policies, Instance Profiles
# ============================================================
set -euo pipefail

AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
AWS_PROFILE="${AWS_PROFILE:-default}"
PROF="--profile $AWS_PROFILE"
OUT="imported/$AWS_PROFILE/$AWS_DEFAULT_REGION/iam"

echo "[IAM] Profile: $AWS_PROFILE"

echo "[IAM] Fetching Users..."
aws iam list-users $PROF \
    --query "Users[*].{name:UserName,id:UserId,arn:Arn,created:CreateDate,passwordLastUsed:PasswordLastUsed}" \
    --output json > "$OUT/users.json"
echo "[IAM] Saved: $OUT/users.json"

echo "[IAM] Fetching Groups..."
aws iam list-groups $PROF \
    --query "Groups[*].{name:GroupName,id:GroupId,arn:Arn}" \
    --output json > "$OUT/groups.json"
echo "[IAM] Saved: $OUT/groups.json"

echo "[IAM] Fetching Roles..."
aws iam list-roles $PROF \
    --query "Roles[*].{name:RoleName,id:RoleId,arn:Arn,path:Path}" \
    --output json > "$OUT/roles.json"
echo "[IAM] Saved: $OUT/roles.json"

echo "[IAM] Fetching customer-managed Policies..."
aws iam list-policies $PROF --scope Local \
    --query "Policies[*].{name:PolicyName,id:PolicyId,arn:Arn,attachmentCount:AttachmentCount}" \
    --output json > "$OUT/policies_custom.json"
echo "[IAM] Saved: $OUT/policies_custom.json"

echo "[IAM] Fetching Instance Profiles..."
aws iam list-instance-profiles $PROF \
    --query "InstanceProfiles[*].{name:InstanceProfileName,id:InstanceProfileId,arn:Arn,roles:Roles[*].RoleName}" \
    --output json > "$OUT/instance_profiles.json"
echo "[IAM] Saved: $OUT/instance_profiles.json"

echo "[IAM] Fetching OIDC Providers..."
aws iam list-open-id-connect-providers $PROF --output json > "$OUT/oidc_providers.json"
echo "[IAM] Saved: $OUT/oidc_providers.json"

echo "[IAM] Fetching SAML Providers..."
aws iam list-saml-providers $PROF --output json > "$OUT/saml_providers.json"
echo "[IAM] Saved: $OUT/saml_providers.json"

echo "[IAM] Fetching per-role inline/attached policies..."
aws iam list-roles $PROF --output json \
    | python3 -c "import json,sys; [print(r['RoleName']) for r in json.load(sys.stdin)['Roles']]" \
    | while IFS= read -r ROLE; do
        echo "  [IAM] Role: $ROLE"
        aws iam list-attached-role-policies $PROF --role-name "$ROLE" --output json > "$OUT/role_${ROLE}_attached.json" 2>/dev/null || true
        aws iam list-role-policies          $PROF --role-name "$ROLE" --output json > "$OUT/role_${ROLE}_inline.json" 2>/dev/null || true
        aws iam get-role                    $PROF --role-name "$ROLE" \
            --query "Role.AssumeRolePolicyDocument" --output json > "$OUT/role_${ROLE}_trust.json" 2>/dev/null || true
    done

echo
echo "[IAM] Done. Review files in $OUT/"
