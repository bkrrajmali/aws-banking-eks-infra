# Five ECR repositories, and the IAM role GitHub Actions uses to push to them.
# Kept apart from the cluster's Terraform, so destroying the lab cluster leaves the images alone.

terraform {
  required_version = ">= 1.9"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.region
}

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "github_sub_prefix" {
  description = "OIDC subject prefix of the app repo, which builds the images. Read it with: gh api repos/bkrrajmali/banking-checkout-app/actions/oidc/customization/sub --jq .sub_claim_prefix"
  type        = string
}

locals {
  services = toset(["gateway", "orders", "customers", "catalog", "inventory"])
}

resource "aws_ecr_repository" "service" {
  for_each             = local.services
  name                 = "banking-eks/${each.key}"
  image_tag_mutability = "IMMUTABLE" # a tag always means the same image

  image_scanning_configuration {
    scan_on_push = true
  }
}

# If the account already has this provider, import it instead of creating a second one.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Only runs on the main branch may push images. Pull requests can't.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${var.github_sub_prefix}:ref:refs/heads/main"]
    }
  }
}

data "aws_iam_policy_document" "push" {
  statement {
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:CompleteLayerUpload",
      "ecr:InitiateLayerUpload",
      "ecr:PutImage",
      "ecr:UploadLayerPart",
    ]
    resources = [for repo in aws_ecr_repository.service : repo.arn]
  }
}

resource "aws_iam_role" "ci" {
  name               = "banking-eks-github-ci"
  assume_role_policy = data.aws_iam_policy_document.trust.json
}

resource "aws_iam_role_policy" "push" {
  name   = "push-images"
  role   = aws_iam_role.ci.id
  policy = data.aws_iam_policy_document.push.json
}

output "aws_role_arn" {
  value = aws_iam_role.ci.arn
}

output "ecr_registry" {
  value = split("/", aws_ecr_repository.service["gateway"].repository_url)[0]
}
