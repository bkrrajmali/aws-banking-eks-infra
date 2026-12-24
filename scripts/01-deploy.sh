#!/usr/bin/env bash
# Create or update everything (VPC, EKS, RDS). Takes about 20 minutes the first time.
# Extra arguments go to terraform apply, e.g. scripts/01-deploy.sh -auto-approve
. "$(dirname "$0")/lib.sh"
need terraform aws
info "terraform init"
terraform -chdir="$TF_DIR" init -upgrade -input=false
info "terraform apply"
terraform -chdir="$TF_DIR" apply -input=false "$@"
info "Done. Next: scripts/02-verify.sh"
