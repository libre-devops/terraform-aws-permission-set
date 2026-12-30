# Test helper, not part of the module: a caller that makes the account and the group in the same
# apply as the permission set. terraform_data stands in for both, because its output is not known
# until apply. Used by tests/defaults.tftest.hcl.

terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  # Declared here so that the test's mocked provider is the one used. Without it Terraform starts
  # the real provider, which looks for credentials.
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

resource "terraform_data" "account" {
  input = "111122223333"
}

resource "terraform_data" "group" {
  input = "f81d4fae-7dec-11d0-a765-00a0c91e6bf6"
}

module "permission_sets" {
  source = "../../"

  instance_arn = "arn:aws:sso:::instance/ssoins-1234567890abcdef"

  permission_sets = {
    "ldo-tst-readonly" = {
      managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]

      assignments = {
        readers = {
          principal_id = terraform_data.group.output
          accounts     = { new = terraform_data.account.output }
        }
      }
    }
  }
}

output "assignment_keys" {
  value = keys(module.permission_sets.assignments)
}
