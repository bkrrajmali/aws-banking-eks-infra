# Private PostgreSQL. The admin password is generated and kept in Secrets Manager
# (never in Terraform state). Pods on the EKS nodes can reach it on port 5432.
module "rds" {
  source = "git::https://github.com/bkrrajmali/aws-terraform-modules.git//modules/rds?ref=v1.3.0"

  name           = "${local.name}-pg"
  db_name        = var.rds.db_name
  username       = var.rds.username
  engine_version = var.rds.engine_version
  instance_class = var.rds.instance_class

  allocated_storage     = var.rds.allocated_storage
  max_allocated_storage = var.rds.max_allocated_storage

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.private_subnets.subnet_ids
  # Managed node groups without a launch template use the cluster security group.
  allowed_security_group_id = module.eks_cluster.cluster_security_group_id
  publicly_accessible       = false

  multi_az                = var.rds.multi_az
  backup_retention_period = var.rds.backup_retention_period
  skip_final_snapshot     = var.rds.skip_final_snapshot
  deletion_protection     = var.rds.deletion_protection
  secret_recovery_days    = var.rds.secret_recovery_days
}
