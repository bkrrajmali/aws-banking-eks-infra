#!/usr/bin/env bash
# Check that every part of the infrastructure is up and reachable.
. "$(dirname "$0")/lib.sh"
need aws kubectl jq terraform
load_env

info "EKS"
st=$(aws eks describe-cluster --name "$CLUSTER" --query cluster.status --output text 2>/dev/null || echo MISSING)
[ "$st" = ACTIVE ] && pass "cluster $CLUSTER is ACTIVE" || fail "cluster $CLUSTER is $st"
aws eks update-kubeconfig --name "$CLUSTER" --region "$AWS_REGION" --alias "$CLUSTER" >/dev/null
ready=$(kubectl get nodes --no-headers 2>/dev/null | awk '$2=="Ready"' | wc -l | tr -d ' ')
[ "${ready:-0}" -ge 1 ] && pass "$ready node(s) Ready" || fail "no Ready nodes"
dns=$(kubectl -n kube-system get deploy coredns -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo 0)
[ "${dns:-0}" -ge 1 ] && pass "CoreDNS running ($dns ready)" || fail "CoreDNS not ready"
for a in vpc-cni kube-proxy eks-pod-identity-agent coredns; do
  s=$(aws eks describe-addon --cluster-name "$CLUSTER" --addon-name "$a" --query addon.status --output text 2>/dev/null || echo MISSING)
  [ "$s" = ACTIVE ] && pass "add-on $a ACTIVE" || fail "add-on $a is $s"
done

info "RDS"
rds_host=$(tf_out rds_endpoint); rds_id="${rds_host%%.*}"
s=$(aws rds describe-db-instances --db-instance-identifier "$rds_id" --query 'DBInstances[0].DBInstanceStatus' --output text 2>/dev/null || echo MISSING)
[ "$s" = available ] && pass "PostgreSQL $rds_id is available ($rds_host)" || fail "PostgreSQL $rds_id is $s"
pub=$(aws rds describe-db-instances --db-instance-identifier "$rds_id" --query 'DBInstances[0].PubliclyAccessible' --output text 2>/dev/null || echo ?)
[ "$pub" = False ] && pass "PostgreSQL is private" || fail "PostgreSQL PubliclyAccessible=$pub"

summary
