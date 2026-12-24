#!/usr/bin/env bash
# Check local tools and AWS access before deploying.
. "$(dirname "$0")/lib.sh"

info "Tools"
for t in aws terraform kubectl jq; do
  if command -v "$t" >/dev/null; then pass "$t found"; else fail "$t not installed"; fi
done
tfv=$(terraform version -json 2>/dev/null | jq -r '.terraform_version' || echo 0)
[ "$(printf '%s\n1.11.0\n' "$tfv" | sort -V | head -1)" = "1.11.0" ] && pass "terraform $tfv (1.11 or newer)" \
  || fail "terraform 1.11 or newer required (found $tfv): the rds module keeps the password write-only"

info "Settings (terraform.tfvars, then *.auto.tfvars: the last one wins)"
tfvars="$TF_DIR/terraform.tfvars"
setting() { cat "$tfvars" "$TF_DIR"/*.auto.tfvars 2>/dev/null | grep -E "$1" | tail -1; }
grep -Eq '"0\.0\.0\.0/0"|xx\.xx\.xx\.xx' <<<"$(setting 'public_access_cidrs[[:space:]]*=')" \
  && warn "eks.public_access_cidrs is not your IP: set it in terraform/my.auto.tfvars (curl -s https://checkip.amazonaws.com)" \
  || pass "Kubernetes API restricted by eks.public_access_cidrs"
grep -q '"your-name"' <<<"$(setting 'Owner[[:space:]]*=')" && warn "tags.Owner is still \"your-name\"" || pass "Owner tag set"
grep -q 'refs/tags/v1.3.0$' <<<"$(git ls-remote --tags https://github.com/bkrrajmali/aws-terraform-modules 2>/dev/null)" \
  && pass "module library tag v1.3.0 reachable" || fail "cannot reach tag v1.3.0 of bkrrajmali/aws-terraform-modules"

info "AWS access"
if id=$(aws sts get-caller-identity --output json 2>/dev/null); then
  pass "signed in as $(jq -r .Arn <<<"$id")"
else
  fail "aws sts get-caller-identity failed: configure credentials (aws configure)"
fi
region=$(sed -nE 's/^[[:space:]]*region[[:space:]]*=[[:space:]]*"([a-z0-9-]+)".*/\1/p' "$tfvars" | head -1)
aws ec2 describe-availability-zones --region "${region:-us-east-1}" --query 'length(AvailabilityZones)' --output text >/dev/null 2>&1 \
  && pass "region ${region:-us-east-1} reachable" || fail "region ${region:-us-east-1} not reachable"
summary
