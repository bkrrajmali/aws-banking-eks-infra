#!/usr/bin/env bash
# Delete everything this project created. Extra arguments go to terraform destroy.
. "$(dirname "$0")/lib.sh"
need terraform
terraform -chdir="$TF_DIR" destroy -input=false "$@"
info "Destroyed. Check nothing tagged Project=$(sed -nE 's/^[[:space:]]*project[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$TF_DIR/terraform.tfvars" | head -1) is left:"
echo "  aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=$(sed -nE 's/^[[:space:]]*project[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$TF_DIR/terraform.tfvars" | head -1) --query 'ResourceTagMappingList[].ResourceARN'"
