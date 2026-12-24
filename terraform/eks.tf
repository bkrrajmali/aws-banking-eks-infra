# ------------------------------- IAM roles ----------------------------------
module "eks_cluster_role" {
  source = "git::https://github.com/bkrrajmali/aws-terraform-modules.git//modules/iam-role?ref=v1.3.0"

  name        = "${local.eks_name}-cluster"
  description = "EKS control plane"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = ["sts:AssumeRole", "sts:TagSession"], Principal = { Service = "eks.amazonaws.com" } }]
  })
  policy_arns = ["${local.policy_arn}/AmazonEKSClusterPolicy"]
}

module "eks_node_role" {
  source = "git::https://github.com/bkrrajmali/aws-terraform-modules.git//modules/iam-role?ref=v1.3.0"

  name        = "${local.eks_name}-node"
  description = "EKS worker nodes"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "ec2.amazonaws.com" } }]
  })
  policy_arns = [
    "${local.policy_arn}/AmazonEKSWorkerNodePolicy",
    "${local.policy_arn}/AmazonEKS_CNI_Policy",
    "${local.policy_arn}/AmazonEC2ContainerRegistryReadOnly",
    "${local.policy_arn}/AmazonSSMManagedInstanceCore", # shell on a node through Session Manager
  ]
}

# ------------------------------- Cluster ------------------------------------
module "eks_cluster" {
  source = "git::https://github.com/bkrrajmali/aws-terraform-modules.git//modules/eks-cluster?ref=v1.3.0"

  cluster_name            = local.eks_name
  kubernetes_version      = var.eks.kubernetes_version
  cluster_role_arn        = module.eks_cluster_role.role_arn
  subnet_ids              = module.private_subnets.subnet_ids
  endpoint_public_access  = var.eks.endpoint_public_access
  endpoint_private_access = var.eks.endpoint_private_access
  public_access_cidrs     = var.eks.public_access_cidrs

  depends_on = [module.private_route_table]
}

# Networking add-ons go on before the nodes so pods get IP addresses at once.
module "eks_addons_pre" {
  source   = "git::https://github.com/bkrrajmali/aws-terraform-modules.git//modules/eks-addon?ref=v1.3.0"
  for_each = toset(["vpc-cni", "kube-proxy", "eks-pod-identity-agent"])

  cluster_name                = module.eks_cluster.cluster_name
  kubernetes_version          = module.eks_cluster.kubernetes_version
  addon_name                  = each.key
  addon_version               = lookup(var.eks.addon_versions, each.key, null)
  resolve_conflicts_on_create = "OVERWRITE"
}

module "eks_node_group" {
  source = "git::https://github.com/bkrrajmali/aws-terraform-modules.git//modules/eks-node-group?ref=v1.3.0"

  cluster_name       = module.eks_cluster.cluster_name
  node_group_name    = "default"
  node_role_arn      = module.eks_node_role.role_arn
  subnet_ids         = module.private_subnets.subnet_ids
  kubernetes_version = module.eks_cluster.kubernetes_version
  ami_type           = var.eks.node_ami_type
  instance_types     = var.eks.node_instance_types
  disk_size          = var.eks.node_disk_size
  min_size           = var.eks.node_min_size
  desired_size       = var.eks.node_desired_size
  max_size           = var.eks.node_max_size

  depends_on = [module.eks_addons_pre]
}

# CoreDNS needs nodes to become ACTIVE.
module "eks_addon_coredns" {
  source = "git::https://github.com/bkrrajmali/aws-terraform-modules.git//modules/eks-addon?ref=v1.3.0"

  cluster_name                = module.eks_cluster.cluster_name
  kubernetes_version          = module.eks_cluster.kubernetes_version
  addon_name                  = "coredns"
  addon_version               = lookup(var.eks.addon_versions, "coredns", null)
  resolve_conflicts_on_create = "OVERWRITE"

  depends_on = [module.eks_node_group]
}
