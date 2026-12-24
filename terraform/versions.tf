terraform {
  # 1.11+ because the rds module keeps the database password write-only (never in state).
  required_version = ">= 1.11.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.0, < 7.0"
    }
    random = {
      source  = "hashicorp/random"
      version = ">= 3.7"
    }
  }

  # Local state by default. For a team, use an S3 backend with locking:
  # backend "s3" {}
}

provider "aws" {
  region = var.region

  default_tags {
    tags = merge({
      Project     = var.project
      Environment = var.environment
      ManagedBy   = "terraform"
    }, var.tags)
  }
}

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_availability_zones" "available" {
  state = "available"
  # Zones where EKS can't place its control plane (e.g. use1-az3 in us-east-1).
  exclude_zone_ids = var.network.exclude_zone_ids
}

locals {
  name       = var.project
  eks_name   = "${var.project}-eks"
  azs        = slice(data.aws_availability_zones.available.names, 0, var.network.az_count)
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy"
}
