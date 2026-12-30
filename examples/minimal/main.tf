data "aws_partition" "current" {}

# The organisation's IAM Identity Center instance, in the provider's region.
data "aws_ssoadmin_instances" "current" {}

locals {
  region = lookup(var.regions, var.loc, "eu-west-2")
}

# Minimal call: one permission set with an AWS managed policy, and nobody assigned to it. Its
# sessions last one hour. The environment comes from the Terraform workspace (terraform.workspace),
# not a variable.
module "permission_sets" {
  source = "../../"

  instance_arn = one(data.aws_ssoadmin_instances.current.arns)

  permission_sets = {
    "${var.short}-${terraform.workspace}-min-readonly" = {
      managed_policy_arns = ["arn:${data.aws_partition.current.partition}:iam::aws:policy/ReadOnlyAccess"]
    }
  }
}
