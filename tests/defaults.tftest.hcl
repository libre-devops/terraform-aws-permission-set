# Plan-time tests for the module. The aws provider is mocked, so no credentials and no cloud calls
# are needed:
#   terraform init -backend=false && terraform test

# The ARN of a permission set is known at plan here, so that a test can follow it to the policies
# and the assignments.
mock_provider "aws" {
  override_during = plan

  mock_resource "aws_ssoadmin_permission_set" {
    defaults = {
      arn = "arn:aws:sso:::permissionSet/ssoins-1234567890abcdef/ps-1234567890abcdef"
    }
  }
}

variables {
  instance_arn = "arn:aws:sso:::instance/ssoins-1234567890abcdef"

  permission_sets = {
    "ldo-tst-readonly" = {
      managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
    }
  }
}

# What the module builds from the required inputs and one policy.
run "secure_defaults" {
  command = plan

  assert {
    condition     = aws_ssoadmin_permission_set.this["ldo-tst-readonly"].name == "ldo-tst-readonly" && aws_ssoadmin_permission_set.this["ldo-tst-readonly"].instance_arn == "arn:aws:sso:::instance/ssoins-1234567890abcdef"
    error_message = "The set's name should be the map key, in the instance given."
  }

  assert {
    condition     = aws_ssoadmin_permission_set.this["ldo-tst-readonly"].session_duration == "PT1H"
    error_message = "A session should last one hour, the shortest AWS takes."
  }

  assert {
    condition     = aws_ssoadmin_permission_set.this["ldo-tst-readonly"].description == null && aws_ssoadmin_permission_set.this["ldo-tst-readonly"].relay_state == null
    error_message = "With no description or relay_state given, none should be sent."
  }

  assert {
    condition     = keys(aws_ssoadmin_managed_policy_attachment.this) == ["ldo-tst-readonly/arn:aws:iam::aws:policy/ReadOnlyAccess"]
    error_message = "The one managed policy should be attached, under the set's name and the policy's ARN."
  }

  assert {
    condition = alltrue([
      length(aws_ssoadmin_customer_managed_policy_attachment.this) == 0,
      length(aws_ssoadmin_permission_set_inline_policy.this) == 0,
      length(aws_ssoadmin_permissions_boundary_attachment.this) == 0,
      length(aws_ssoadmin_account_assignment.this) == 0,
    ])
    error_message = "A set should get no other policy, no boundary and no assignment unless they are asked for."
  }
}

run "settings_pass_through" {
  command = plan

  variables {
    region = "eu-west-1"
    permission_sets = {
      "ldo-tst-admins" = {
        description      = "Runs the platform."
        session_duration = "PT8H30M"
        relay_state      = "https://eu-west-1.console.aws.amazon.com/s3/"

        managed_policy_arns       = ["arn:aws:iam::aws:policy/AdministratorAccess"]
        customer_managed_policies = [{ name = "ldo-guardrail" }]
        inline_policy_statements  = [{ effect = "Deny", actions = ["s3:DeleteBucket"] }]
        permissions_boundary      = { managed_policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess" }

        assignments = {
          platform = { principal_id = "f81d4fae-7dec-11d0-a765-00a0c91e6bf6", accounts = { dev = "111122223333" } }
        }

        timeouts = { create = "11m", update = "12m", delete = "13m" }
      }
    }
  }

  assert {
    condition     = aws_ssoadmin_permission_set.this["ldo-tst-admins"].description == "Runs the platform." && aws_ssoadmin_permission_set.this["ldo-tst-admins"].session_duration == "PT8H30M" && aws_ssoadmin_permission_set.this["ldo-tst-admins"].relay_state == "https://eu-west-1.console.aws.amazon.com/s3/"
    error_message = "description, session_duration and relay_state should pass through."
  }

  assert {
    condition = alltrue([
      aws_ssoadmin_permission_set.this["ldo-tst-admins"].region == "eu-west-1",
      aws_ssoadmin_managed_policy_attachment.this["ldo-tst-admins/arn:aws:iam::aws:policy/AdministratorAccess"].region == "eu-west-1",
      aws_ssoadmin_customer_managed_policy_attachment.this["ldo-tst-admins/ldo-guardrail"].region == "eu-west-1",
      aws_ssoadmin_permission_set_inline_policy.this["ldo-tst-admins"].region == "eu-west-1",
      aws_ssoadmin_permissions_boundary_attachment.this["ldo-tst-admins"].region == "eu-west-1",
      aws_ssoadmin_account_assignment.this["ldo-tst-admins/platform/dev"].region == "eu-west-1",
    ])
    error_message = "region should reach the set, its policies, its boundary and its assignments."
  }

  assert {
    condition = alltrue([
      aws_ssoadmin_managed_policy_attachment.this["ldo-tst-admins/arn:aws:iam::aws:policy/AdministratorAccess"].instance_arn == var.instance_arn,
      aws_ssoadmin_customer_managed_policy_attachment.this["ldo-tst-admins/ldo-guardrail"].instance_arn == var.instance_arn,
      aws_ssoadmin_permission_set_inline_policy.this["ldo-tst-admins"].instance_arn == var.instance_arn,
      aws_ssoadmin_permissions_boundary_attachment.this["ldo-tst-admins"].instance_arn == var.instance_arn,
      aws_ssoadmin_account_assignment.this["ldo-tst-admins/platform/dev"].instance_arn == var.instance_arn,
    ])
    error_message = "instance_arn should reach every resource."
  }

  assert {
    condition     = aws_ssoadmin_permission_set.this["ldo-tst-admins"].timeouts.update == "12m"
    error_message = "The set itself should take the update timeout."
  }

  assert {
    condition = alltrue([
      for t in [
        aws_ssoadmin_managed_policy_attachment.this["ldo-tst-admins/arn:aws:iam::aws:policy/AdministratorAccess"].timeouts,
        aws_ssoadmin_customer_managed_policy_attachment.this["ldo-tst-admins/ldo-guardrail"].timeouts,
        aws_ssoadmin_permission_set_inline_policy.this["ldo-tst-admins"].timeouts,
        aws_ssoadmin_permissions_boundary_attachment.this["ldo-tst-admins"].timeouts,
        aws_ssoadmin_account_assignment.this["ldo-tst-admins/platform/dev"].timeouts,
      ] : t.create == "11m" && t.delete == "13m"
    ])
    error_message = "The create and delete timeouts should reach the set's policies, boundary and assignments."
  }
}

run "tags_are_merged" {
  command = plan

  variables {
    tags = { Environment = "tst", Owner = "platform" }
    permission_sets = {
      "ldo-tst-readonly" = {
        managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
        tags                = { Access = "Read", Owner = "security" }
      }
    }
  }

  assert {
    condition     = aws_ssoadmin_permission_set.this["ldo-tst-readonly"].tags == tomap({ Environment = "tst", Owner = "security", Access = "Read" })
    error_message = "A set's own tags should be merged over the module's tags."
  }
}

run "managed_policies" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-readers" = {
        managed_policy_arns = [
          "arn:aws:iam::aws:policy/ReadOnlyAccess",
          "arn:aws:iam::aws:policy/job-function/ViewOnlyAccess",
          "arn:aws:iam::aws:policy/ReadOnlyAccess",
        ]
      }
      "ldo-tst-auditors" = {
        managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
      }
    }
  }

  assert {
    condition = keys(aws_ssoadmin_managed_policy_attachment.this) == [
      "ldo-tst-auditors/arn:aws:iam::aws:policy/ReadOnlyAccess",
      "ldo-tst-readers/arn:aws:iam::aws:policy/ReadOnlyAccess",
      "ldo-tst-readers/arn:aws:iam::aws:policy/job-function/ViewOnlyAccess",
    ]
    error_message = "Each policy should be attached once to each set that names it."
  }

  assert {
    condition     = aws_ssoadmin_managed_policy_attachment.this["ldo-tst-readers/arn:aws:iam::aws:policy/job-function/ViewOnlyAccess"].managed_policy_arn == "arn:aws:iam::aws:policy/job-function/ViewOnlyAccess"
    error_message = "The policy's ARN should pass through."
  }
}

run "customer_managed_policies" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-developers" = {
        customer_managed_policies = [
          { name = "ldo-developer" },
          { name = "ldo-developer", path = "/platform/teams/" },
        ]
      }
    }
  }

  assert {
    condition     = keys(aws_ssoadmin_customer_managed_policy_attachment.this) == ["ldo-tst-developers/ldo-developer", "ldo-tst-developers/platform/teams/ldo-developer"]
    error_message = "Each policy should be attached under the set's name, then the policy's path and name."
  }

  assert {
    condition     = aws_ssoadmin_customer_managed_policy_attachment.this["ldo-tst-developers/ldo-developer"].customer_managed_policy_reference[0].name == "ldo-developer" && aws_ssoadmin_customer_managed_policy_attachment.this["ldo-tst-developers/ldo-developer"].customer_managed_policy_reference[0].path == "/"
    error_message = "The name should pass through, and path should default to /."
  }

  assert {
    condition     = aws_ssoadmin_customer_managed_policy_attachment.this["ldo-tst-developers/platform/teams/ldo-developer"].customer_managed_policy_reference[0].path == "/platform/teams/"
    error_message = "path should pass through."
  }
}

run "builds_the_inline_policy" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-developers" = {
        inline_policy_statements = [
          {
            sid       = "ReadFromTheOffice"
            actions   = ["s3:GetObject", "s3:ListBucket"]
            resources = ["arn:aws:s3:::example", "arn:aws:s3:::example/*"]
            conditions = [
              { test = "IpAddress", variable = "aws:SourceIp", values = ["192.0.2.0/24"] },
              { test = "IpAddress", variable = "aws:SourceIp", values = ["198.51.100.0/24"] },
              { test = "StringEquals", variable = "aws:RequestedRegion", values = ["eu-west-2"] },
            ]
          },
          {
            effect      = "Deny"
            not_actions = ["s3:*"]
          },
        ]
      }
    }
  }

  assert {
    condition     = jsondecode(aws_ssoadmin_permission_set_inline_policy.this["ldo-tst-developers"].inline_policy).Version == "2012-10-17" && length(jsondecode(aws_ssoadmin_permission_set_inline_policy.this["ldo-tst-developers"].inline_policy).Statement) == 2
    error_message = "The statements should make one policy, in the current policy language."
  }

  assert {
    condition = jsondecode(aws_ssoadmin_permission_set_inline_policy.this["ldo-tst-developers"].inline_policy).Statement[0] == {
      Sid      = "ReadFromTheOffice"
      Effect   = "Allow"
      Action   = ["s3:GetObject", "s3:ListBucket"]
      Resource = ["arn:aws:s3:::example", "arn:aws:s3:::example/*"]
      Condition = {
        IpAddress    = { "aws:SourceIp" = ["192.0.2.0/24", "198.51.100.0/24"] }
        StringEquals = { "aws:RequestedRegion" = ["eu-west-2"] }
      }
    }
    error_message = "A statement should be written as given, with effect Allow, no principal, and conditions grouped by test, then by variable."
  }

  assert {
    condition     = jsondecode(aws_ssoadmin_permission_set_inline_policy.this["ldo-tst-developers"].inline_policy).Statement[1] == { Effect = "Deny", NotAction = ["s3:*"], Resource = ["*"] }
    error_message = "not_actions should be written as NotAction, resources should default to everything, and nothing that was not given should be written."
  }
}

run "takes_a_whole_inline_policy" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-billing" = {
        inline_policy = "{\"Version\":\"2012-10-17\",\"Statement\":{\"Sid\":\"ReadCosts\",\"Effect\":\"Allow\",\"Action\":\"ce:Get*\",\"Resource\":\"*\"}}"
      }
    }
  }

  assert {
    condition     = jsondecode(aws_ssoadmin_permission_set_inline_policy.this["ldo-tst-billing"].inline_policy) == { Version = "2012-10-17", Statement = { Sid = "ReadCosts", Effect = "Allow", Action = "ce:Get*", Resource = "*" } }
    error_message = "A whole policy should be written as given."
  }
}

run "boundary_from_an_aws_managed_policy" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-developers" = {
        managed_policy_arns  = ["arn:aws:iam::aws:policy/AdministratorAccess"]
        permissions_boundary = { managed_policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess" }
      }
    }
  }

  assert {
    condition     = aws_ssoadmin_permissions_boundary_attachment.this["ldo-tst-developers"].permissions_boundary[0].managed_policy_arn == "arn:aws:iam::aws:policy/PowerUserAccess" && length(aws_ssoadmin_permissions_boundary_attachment.this["ldo-tst-developers"].permissions_boundary[0].customer_managed_policy_reference) == 0
    error_message = "The boundary should name the AWS managed policy and nothing else."
  }
}

run "boundary_from_a_customer_managed_policy" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-developers" = {
        managed_policy_arns  = ["arn:aws:iam::aws:policy/AdministratorAccess"]
        permissions_boundary = { customer_managed_policy = { name = "ldo-boundary", path = "/platform/" } }
      }
      "ldo-tst-operators" = {
        managed_policy_arns  = ["arn:aws:iam::aws:policy/AdministratorAccess"]
        permissions_boundary = { customer_managed_policy = { name = "ldo-boundary" } }
      }
    }
  }

  assert {
    condition     = aws_ssoadmin_permissions_boundary_attachment.this["ldo-tst-developers"].permissions_boundary[0].customer_managed_policy_reference[0].name == "ldo-boundary" && aws_ssoadmin_permissions_boundary_attachment.this["ldo-tst-developers"].permissions_boundary[0].customer_managed_policy_reference[0].path == "/platform/"
    error_message = "The boundary should name your own policy by name and path."
  }

  assert {
    condition     = aws_ssoadmin_permissions_boundary_attachment.this["ldo-tst-operators"].permissions_boundary[0].customer_managed_policy_reference[0].path == "/"
    error_message = "The path of a boundary policy should default to /."
  }
}

run "assigns_one_group_on_two_accounts" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-readonly" = {
        managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
        assignments = {
          readers = {
            principal_id = "f81d4fae-7dec-11d0-a765-00a0c91e6bf6"
            accounts     = { dev = "111122223333", prd = "444455556666" }
          }
          auditors = {
            principal_id = "1234567890-f81d4fae-7dec-11d0-a765-00a0c91e6bf6"
            accounts     = { prd = "444455556666" }
          }
        }
      }
    }
  }

  assert {
    condition     = keys(aws_ssoadmin_account_assignment.this) == ["ldo-tst-readonly/auditors/prd", "ldo-tst-readonly/readers/dev", "ldo-tst-readonly/readers/prd"]
    error_message = "There should be one assignment for each account, keyed by the set's name, the assignment's label and the account's label."
  }

  assert {
    condition     = alltrue([for a in aws_ssoadmin_account_assignment.this : a.principal_type == "GROUP" && a.target_type == "AWS_ACCOUNT"])
    error_message = "principal_type should default to GROUP and target_type to AWS_ACCOUNT."
  }

  assert {
    condition     = aws_ssoadmin_account_assignment.this["ldo-tst-readonly/readers/dev"].target_id == "111122223333" && aws_ssoadmin_account_assignment.this["ldo-tst-readonly/readers/prd"].target_id == "444455556666"
    error_message = "Each assignment should be on its own account."
  }

  assert {
    condition = alltrue([
      aws_ssoadmin_account_assignment.this["ldo-tst-readonly/readers/dev"].principal_id == "f81d4fae-7dec-11d0-a765-00a0c91e6bf6",
      aws_ssoadmin_account_assignment.this["ldo-tst-readonly/readers/prd"].principal_id == "f81d4fae-7dec-11d0-a765-00a0c91e6bf6",
      aws_ssoadmin_account_assignment.this["ldo-tst-readonly/auditors/prd"].principal_id == "1234567890-f81d4fae-7dec-11d0-a765-00a0c91e6bf6",
    ])
    error_message = "Each account of an assignment should get the assignment's principal."
  }
}

# The caller makes the account and the group itself, so neither id is known at plan.
run "assigns_an_account_made_in_the_same_apply" {
  command = plan

  module {
    source = "./tests/new_account_caller"
  }

  assert {
    condition     = output.assignment_keys == ["ldo-tst-readonly/readers/new"]
    error_message = "An assignment should be planned from its labels while the ids are still unknown."
  }
}

run "policies_and_assignments_follow_their_own_set" {
  command = plan

  override_resource {
    target          = aws_ssoadmin_permission_set.this["ldo-tst-one"]
    override_during = plan
    values          = { arn = "arn:aws:sso:::permissionSet/ssoins-1234567890abcdef/ps-1111111111111111" }
  }

  override_resource {
    target          = aws_ssoadmin_permission_set.this["ldo-tst-two"]
    override_during = plan
    values          = { arn = "arn:aws:sso:::permissionSet/ssoins-1234567890abcdef/ps-2222222222222222" }
  }

  variables {
    permission_sets = {
      "ldo-tst-one" = {
        managed_policy_arns       = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
        customer_managed_policies = [{ name = "ldo-one" }]
        inline_policy_statements  = [{ actions = ["s3:ListAllMyBuckets"] }]
        permissions_boundary      = { managed_policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess" }
        assignments               = { team = { principal_id = "f81d4fae-7dec-11d0-a765-00a0c91e6bf6", accounts = { dev = "111122223333" } } }
      }
      "ldo-tst-two" = {
        managed_policy_arns       = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
        customer_managed_policies = [{ name = "ldo-two" }]
        inline_policy_statements  = [{ actions = ["ec2:Describe*"] }]
        permissions_boundary      = { managed_policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess" }
        assignments               = { team = { principal_id = "f81d4fae-7dec-11d0-a765-00a0c91e6bf6", accounts = { dev = "111122223333" } } }
      }
    }
  }

  assert {
    condition = alltrue([
      endswith(aws_ssoadmin_managed_policy_attachment.this["ldo-tst-one/arn:aws:iam::aws:policy/ReadOnlyAccess"].permission_set_arn, "ps-1111111111111111"),
      endswith(aws_ssoadmin_customer_managed_policy_attachment.this["ldo-tst-one/ldo-one"].permission_set_arn, "ps-1111111111111111"),
      endswith(aws_ssoadmin_permission_set_inline_policy.this["ldo-tst-one"].permission_set_arn, "ps-1111111111111111"),
      endswith(aws_ssoadmin_permissions_boundary_attachment.this["ldo-tst-one"].permission_set_arn, "ps-1111111111111111"),
      endswith(aws_ssoadmin_account_assignment.this["ldo-tst-one/team/dev"].permission_set_arn, "ps-1111111111111111"),
    ])
    error_message = "The first set's policies, boundary and assignment should be on the first set."
  }

  assert {
    condition = alltrue([
      endswith(aws_ssoadmin_managed_policy_attachment.this["ldo-tst-two/arn:aws:iam::aws:policy/ReadOnlyAccess"].permission_set_arn, "ps-2222222222222222"),
      endswith(aws_ssoadmin_customer_managed_policy_attachment.this["ldo-tst-two/ldo-two"].permission_set_arn, "ps-2222222222222222"),
      endswith(aws_ssoadmin_permission_set_inline_policy.this["ldo-tst-two"].permission_set_arn, "ps-2222222222222222"),
      endswith(aws_ssoadmin_permissions_boundary_attachment.this["ldo-tst-two"].permission_set_arn, "ps-2222222222222222"),
      endswith(aws_ssoadmin_account_assignment.this["ldo-tst-two/team/dev"].permission_set_arn, "ps-2222222222222222"),
    ])
    error_message = "The second set's policies, boundary and assignment should be on the second set."
  }
}

run "outputs" {
  command = plan

  variables {
    tags = { Environment = "tst" }
    permission_sets = {
      "ldo-tst-readonly" = {
        managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
        assignments         = { readers = { principal_id = "f81d4fae-7dec-11d0-a765-00a0c91e6bf6", accounts = { dev = "111122223333", prd = "444455556666" } } }
      }
      "ldo-tst-billing" = {
        inline_policy_statements = [{ actions = ["ce:Get*"] }]
      }
    }
  }

  assert {
    condition     = output.arns["ldo-tst-readonly"] == "arn:aws:sso:::permissionSet/ssoins-1234567890abcdef/ps-1234567890abcdef" && keys(output.arns) == ["ldo-tst-billing", "ldo-tst-readonly"]
    error_message = "arns should hold the ARN of every set, by name."
  }

  assert {
    condition = output.assignments == {
      for account, id in { dev = "111122223333", prd = "444455556666" } : "ldo-tst-readonly/readers/${account}" => {
        permission_set_arn     = "arn:aws:sso:::permissionSet/ssoins-1234567890abcdef/ps-1234567890abcdef"
        principal_id           = "f81d4fae-7dec-11d0-a765-00a0c91e6bf6"
        principal_type         = "GROUP"
        target_id              = id
      }
    }
    error_message = "assignments should say who has which set on which account."
  }

  assert {
    condition     = keys(output.inline_policies) == ["ldo-tst-billing"] && jsondecode(output.inline_policies["ldo-tst-billing"]).Statement[0].Action == ["ce:Get*"]
    error_message = "inline_policies should hold the policy written, for the sets with one."
  }

  assert {
    condition     = output.permission_sets["ldo-tst-billing"].name == "ldo-tst-billing" && output.permission_sets["ldo-tst-billing"].session_duration == "PT1H"
    error_message = "permission_sets should hold the full resources, by name."
  }

  assert {
    condition     = output.tags["ldo-tst-readonly"] == tomap({ Environment = "tst" })
    error_message = "tags should hold the tags of every set, by name."
  }
}

run "warns_when_there_are_no_permission_sets" {
  command = plan

  variables {
    permission_sets = {}
  }

  expect_failures = [check.has_permission_sets]
}

run "warns_when_assigned_to_a_user" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-readonly" = {
        managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
        assignments = {
          one-person = { principal_id = "f81d4fae-7dec-11d0-a765-00a0c91e6bf6", principal_type = "USER", accounts = { dev = "111122223333" } }
        }
      }
    }
  }

  expect_failures = [check.assigned_to_groups]

  assert {
    condition     = aws_ssoadmin_account_assignment.this["ldo-tst-readonly/one-person/dev"].principal_type == "USER"
    error_message = "principal_type should pass through."
  }
}

# A boundary limits what a set grants. On its own it grants nothing.
run "warns_when_a_set_grants_nothing" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-empty" = { permissions_boundary = { managed_policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess" } }
    }
  }

  expect_failures = [check.permission_sets_grant_something]
}

run "each_kind_of_policy_grants_something" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-managed"    = { managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"] }
      "ldo-tst-customer"   = { customer_managed_policies = [{ name = "ldo-developer" }] }
      "ldo-tst-statements" = { inline_policy_statements = [{ actions = ["s3:ListAllMyBuckets"] }] }
      "ldo-tst-whole"      = { inline_policy = "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Effect\":\"Allow\",\"Action\":\"ce:Get*\",\"Resource\":\"*\"}]}" }
    }
  }

  assert {
    condition     = length(aws_ssoadmin_permission_set.this) == 4 && keys(aws_ssoadmin_permission_set_inline_policy.this) == ["ldo-tst-statements", "ldo-tst-whole"]
    error_message = "Each of the four sets should be made, two of them with an inline policy."
  }
}

run "accepts_what_aws_takes" {
  command = plan

  variables {
    permission_sets = {
      "A+b=c,d.e@f_g-0123456789-0123456" = {
        description         = "Façade: 100% \"quoted\", over\ntwo lines."
        session_duration    = "PT12H"
        managed_policy_arns = ["arn:aws-us-gov:iam::aws:policy/aws-service-role/Example"]
      }
      "x" = {
        session_duration          = "P0DT5400.5S"
        customer_managed_policies = [{ name = "a+b=c,d.e@f_g-h", path = "/a.b,c+d@e=f_g-h/i/" }]
      }
    }
  }

  assert {
    condition     = length(aws_ssoadmin_permission_set.this) == 2
    error_message = "Names, descriptions, durations, ARNs and paths at the edge of what AWS takes should be accepted."
  }
}

run "rejects_an_instance_that_is_not_there" {
  command = plan

  variables {
    instance_arn = null
  }

  expect_failures = [var.instance_arn]
}

run "rejects_another_kind_of_arn_as_the_instance" {
  command = plan

  variables {
    instance_arn = "arn:aws:iam::111122223333:role/example"
  }

  expect_failures = [var.instance_arn]
}

run "rejects_a_name_with_a_space" {
  command = plan

  variables {
    permission_sets = {
      "ldo tst readonly" = { managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"] }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_a_name_over_32_characters" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-a-name-that-is-far-too-long" = { managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"] }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_an_empty_description" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-readonly" = { description = "", managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"] }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_a_description_with_a_curly_quote" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-readonly" = { description = "The team\u2019s access.", managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"] }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_a_session_duration_that_is_not_iso_8601" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-readonly" = { session_duration = "1h", managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"] }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_a_session_duration_with_no_number" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-readonly" = { session_duration = "PT", managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"] }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_your_own_policy_as_a_managed_policy" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-readonly" = { managed_policy_arns = ["arn:aws:iam::111122223333:policy/ldo-developer"] }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_an_arn_as_a_customer_managed_policy" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-developers" = { customer_managed_policies = [{ name = "arn:aws:iam::111122223333:policy/ldo-developer" }] }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_a_path_with_no_slash_at_the_end" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-developers" = { customer_managed_policies = [{ name = "ldo-developer", path = "/platform" }] }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_a_bad_path_in_a_boundary" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-developers" = {
        managed_policy_arns  = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
        permissions_boundary = { customer_managed_policy = { name = "ldo-boundary", path = "platform/" } }
      }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_two_inline_policies" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-billing" = {
        inline_policy            = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
        inline_policy_statements = [{ actions = ["ce:Get*"] }]
      }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_an_inline_policy_that_is_not_json" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-billing" = { inline_policy = "Allow ce:Get*" }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_an_unknown_effect" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-billing" = { inline_policy_statements = [{ effect = "Permit", actions = ["ce:Get*"] }] }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_a_statement_with_no_resource" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-billing" = { inline_policy_statements = [{ actions = ["ce:Get*"], resources = [] }] }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_a_statement_with_actions_and_not_actions" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-billing" = { inline_policy_statements = [{ actions = ["ce:Get*"], not_actions = ["s3:*"] }] }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_a_statement_with_no_action" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-billing" = { inline_policy_statements = [{ sid = "Nothing" }] }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_a_statement_with_an_empty_action_list" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-billing" = { inline_policy_statements = [{ actions = [] }] }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_a_boundary_with_two_policies" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-developers" = {
        managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
        permissions_boundary = {
          managed_policy_arn      = "arn:aws:iam::aws:policy/PowerUserAccess"
          customer_managed_policy = { name = "ldo-boundary" }
        }
      }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_a_boundary_with_no_policy" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-developers" = {
        managed_policy_arns  = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
        permissions_boundary = {}
      }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_your_own_policy_as_a_managed_boundary" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-developers" = {
        managed_policy_arns  = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
        permissions_boundary = { managed_policy_arn = "arn:aws:iam::111122223333:policy/ldo-boundary" }
      }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_an_unknown_principal_type" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-readonly" = {
        managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
        assignments         = { app = { principal_id = "f81d4fae-7dec-11d0-a765-00a0c91e6bf6", principal_type = "ROLE", accounts = { dev = "111122223333" } } }
      }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_an_unknown_target_type" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-readonly" = {
        managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
        assignments         = { readers = { principal_id = "f81d4fae-7dec-11d0-a765-00a0c91e6bf6", accounts = { dev = "111122223333" }, target_type = "AWS_OU" } }
      }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_an_assignment_with_no_account" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-readonly" = {
        managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
        assignments         = { readers = { principal_id = "f81d4fae-7dec-11d0-a765-00a0c91e6bf6", accounts = {} } }
      }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_an_account_id_that_is_not_12_digits" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-readonly" = {
        managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
        assignments         = { readers = { principal_id = "f81d4fae-7dec-11d0-a765-00a0c91e6bf6", accounts = { dev = "111122223333", prd = "44445555666" } } }
      }
    }
  }

  expect_failures = [var.permission_sets]
}

run "rejects_an_account_listed_twice_in_one_assignment" {
  command = plan

  variables {
    permission_sets = {
      "ldo-tst-readonly" = {
        managed_policy_arns = ["arn:aws:iam::aws:policy/ReadOnlyAccess"]
        assignments         = { readers = { principal_id = "f81d4fae-7dec-11d0-a765-00a0c91e6bf6", accounts = { dev = "111122223333", sandbox = "111122223333" } } }
      }
    }
  }

  expect_failures = [var.permission_sets]
}
