#!/usr/bin/env bash
# How to reach each part. Usage:
#   scripts/03-connect.sh            print the connection details
#   scripts/03-connect.sh psql       open psql to RDS from a temporary pod in the cluster
. "$(dirname "$0")/lib.sh"
need aws terraform
load_env
case "${1:-}" in
psql)
  need kubectl jq
  aws eks update-kubeconfig --name "$CLUSTER" --region "$AWS_REGION" --alias "$CLUSTER" >/dev/null
  secret=$(aws secretsmanager get-secret-value --secret-id "$(tf_out rds_secret_arn)" --query SecretString --output text)
  info "User: $(jq -r .username <<<"$secret"). Type the password when asked; print it with:"
  echo "  aws secretsmanager get-secret-value --secret-id $(tf_out rds_secret_arn) --query SecretString --output text | jq -r .password"
  kubectl run "psql-$(date +%s)" --rm -it --restart=Never --image=public.ecr.aws/docker/library/postgres:16 -- \
    psql "host=$(tf_out rds_endpoint) port=$(tf_out rds_port) dbname=$(tf_out rds_db_name) user=$(jq -r .username <<<"$secret") sslmode=require" ;;
*)
  cat <<EOT
Kubernetes : $(tf_out kubeconfig_command)
             kubectl get nodes
PostgreSQL : $(tf_out rds_endpoint):$(tf_out rds_port), database $(tf_out rds_db_name), private: reach it from inside the VPC
             (or: scripts/03-connect.sh psql)
             credentials: Secrets Manager $(tf_out rds_secret_arn)
EOT
  ;;
esac
