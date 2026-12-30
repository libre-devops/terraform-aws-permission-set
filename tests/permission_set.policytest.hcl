policytest {
  targets = ["permission_set.policy.hcl"]
}

# What the module builds when only the required inputs are given.
resource "aws_ssoadmin_account_assignment" "module_defaults" {
  attrs = {
    principal_type = "GROUP"
  }
}

resource "aws_ssoadmin_account_assignment" "assigned_to_a_user" {
  expect_failure = true
  attrs = {
    principal_type = "USER"
  }
}
