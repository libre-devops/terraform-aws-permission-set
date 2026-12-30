data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

# The organisation's IAM Identity Center instance, in the provider's region.
data "aws_ssoadmin_instances" "current" {}

locals {
  region = lookup(var.regions, var.loc, "eu-west-2")

  group_name       = "${var.short}-${terraform.workspace}-complete-readers"
  readers_set_name = "${var.short}-${terraform.workspace}-complete-readers"
  billing_set_name = "${var.short}-${terraform.workspace}-complete-billing"
}

module "tags" {
  source  = "libre-devops/tags/aws"
  version = "~> 6.0"

  environment = "prd"
  cost_centre = "1888/67"
  owner       = "platform@example.com"

  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo

  additional_tags = {
    Application = "terraform-aws-permission-set"
    ManagedBy   = "Terraform"
  }
}

# The group that is given the first set. It has no members, so nobody gets in.
module "identity_store" {
  # Pinned to a commit until the first release of the module is on the Terraform Registry.
  source = "git::https://github.com/libre-devops/terraform-aws-identity-store.git?ref=c7768a5159001c0298f6d54af2c5ec79944243b6"

  identity_store_id = one(data.aws_ssoadmin_instances.current.identity_store_ids)
  region            = local.region

  groups = {
    (local.group_name) = {
      description = "The readers of the terraform-aws-permission-set complete example."
    }
  }
}

# Complete call: a set with every kind of policy that needs nothing in the account first, assigned
# to a group, and a set with a whole inline policy.
module "permission_sets" {
  source = "../../"

  instance_arn = one(data.aws_ssoadmin_instances.current.arns)
  region       = local.region
  tags         = module.tags.tags

  permission_sets = {
    # Reads the account, and cannot delete from S3 whatever policy is added to it later. The
    # boundary is the most it can grant. A session lasts two hours and opens on the S3 console.
    (local.readers_set_name) = {
      description      = "Reads the account. Cannot delete S3 buckets or objects."
      session_duration = "PT2H"
      relay_state      = "https://${local.region}.console.aws.amazon.com/s3/"

      managed_policy_arns = [
        "arn:${data.aws_partition.current.partition}:iam::aws:policy/ReadOnlyAccess",
        "arn:${data.aws_partition.current.partition}:iam::aws:policy/job-function/ViewOnlyAccess",
      ]

      inline_policy_statements = [{
        sid     = "DenyS3Deletes"
        effect  = "Deny"
        actions = ["s3:DeleteBucket", "s3:DeleteObject*"]
      }]

      permissions_boundary = {
        managed_policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/PowerUserAccess"
      }

      # The group is made in this same apply: the labels are what Terraform needs to know at plan.
      assignments = {
        readers = {
          principal_id = module.identity_store.group_ids[local.group_name]
          accounts     = { this = data.aws_caller_identity.current.account_id }
        }
      }

      tags = { Access = "Read" }
    }

    # The whole inline policy as JSON. Nobody is assigned to this set.
    (local.billing_set_name) = {
      description = "Reads costs and budgets."

      inline_policy = jsonencode({
        Version = "2012-10-17"
        Statement = [{
          Sid      = "ReadCostsAndBudgets"
          Effect   = "Allow"
          Action   = ["ce:Get*", "ce:Describe*", "budgets:ViewBudget"]
          Resource = "*"
        }]
      })
    }
  }
}
