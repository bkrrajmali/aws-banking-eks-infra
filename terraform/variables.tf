# Every setting lives here and is set in terraform.tfvars.
# Each block below is one section of terraform.tfvars; any key you leave out
# keeps the default shown here.

# =============================== General ===================================
variable "region" {
  description = "AWS region for everything."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Name prefix for every resource."
  type        = string
  default     = "banking-eks"
}

variable "environment" {
  description = "Value of the Environment tag."
  type        = string
  default     = "sandbox"
}

variable "tags" {
  description = "Extra tags added to every resource (e.g. Owner, CostCenter)."
  type        = map(string)
  default     = {}
}

# =============================== Network ===================================
variable "network" {
  description = "VPC, subnets and NAT. One NAT gateway serves all private subnets (sandbox cost)."
  type = object({
    vpc_cidr             = optional(string, "10.70.0.0/16")
    az_count             = optional(number, 2)
    public_subnet_cidrs  = optional(list(string), ["10.70.0.0/24", "10.70.1.0/24"])
    private_subnet_cidrs = optional(list(string), ["10.70.16.0/20", "10.70.32.0/20"])
    # AZ IDs to skip. Defaults are zones where EKS can't run its control plane.
    exclude_zone_ids = optional(list(string), ["use1-az3", "usw1-az2", "cac1-az3"])
  })
  default = {}

  validation {
    condition     = length(var.network.public_subnet_cidrs) == var.network.az_count && length(var.network.private_subnet_cidrs) == var.network.az_count
    error_message = "Give exactly az_count public and az_count private subnet CIDRs."
  }
}

# ================================= EKS =====================================
variable "eks" {
  description = "EKS cluster, node group and add-ons."
  type = object({
    kubernetes_version      = optional(string, "1.33")
    endpoint_public_access  = optional(bool, true)
    endpoint_private_access = optional(bool, true)
    # Who may reach the Kubernetes API. Set your own IP, e.g. ["203.0.113.10/32"].
    public_access_cidrs = optional(list(string), ["0.0.0.0/0"])

    node_instance_types = optional(list(string), ["t3.large"])
    node_ami_type       = optional(string, "AL2023_x86_64_STANDARD")
    node_disk_size      = optional(number, 20)
    node_min_size       = optional(number, 2)
    node_desired_size   = optional(number, 2)
    node_max_size       = optional(number, 3)

    # Pin add-on versions, e.g. { coredns = "v1.11.4-eksbuild.2" }. Unlisted = latest for the cluster version.
    addon_versions = optional(map(string), {})
  })
  default = {}
}

# ================================= RDS =====================================
variable "rds" {
  description = "Managed PostgreSQL in the private subnets."
  type = object({
    instance_class          = optional(string, "db.t4g.medium")
    engine_version          = optional(string, "16")
    db_name                 = optional(string, "bankdb")
    username                = optional(string, "bankadmin")
    allocated_storage       = optional(number, 20)
    max_allocated_storage   = optional(number, 50)
    multi_az                = optional(bool, false)
    backup_retention_period = optional(number, 1)
    skip_final_snapshot     = optional(bool, true)
    deletion_protection     = optional(bool, false)
    secret_recovery_days    = optional(number, 0) # 0 lets you destroy and recreate at once
  })
  default = {}
}

