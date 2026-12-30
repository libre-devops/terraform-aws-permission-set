# IAM Identity Center permission sets keyed by name, with their policies, a permissions boundary and
# their assignments to accounts. A set's sessions last one hour and its assignments go to groups,
# unless the set says otherwise.

locals {
  # The keys are made of names, ARNs and labels only, so they are known at plan even when a group or
  # an account is made in the same apply.
  managed_policies = {
    for policy in flatten([
      for name, s in var.permission_sets : [
        for arn in distinct(s.managed_policy_arns) : { key = "${name}/${arn}", permission_set = name, arn = arn }
      ]
    ]) : policy.key => policy
  }

  customer_managed_policies = {
    for policy in flatten([
      for name, s in var.permission_sets : [
        for p in distinct(s.customer_managed_policies) : { key = "${name}${p.path}${p.name}", permission_set = name, name = p.name, path = p.path }
      ]
    ]) : policy.key => policy
  }

  # One for each account an assignment names.
  assignments = {
    for assignment in flatten([
      for name, s in var.permission_sets : [
        for label, a in s.assignments : [
          for account in keys(a.accounts) : { key = "${name}/${label}/${account}", permission_set = name, label = label, account = account }
        ]
      ]
    ]) : assignment.key => assignment
  }

  # An identity policy: it names no principal, because the role it lands on is the principal.
  built_policies = {
    for name, s in var.permission_sets : name => jsonencode({
      Version = "2012-10-17"
      Statement = [
        for statement in s.inline_policy_statements : merge(
          statement.sid == null ? {} : { Sid = statement.sid },
          { Effect = statement.effect },
          statement.actions == null ? {} : { Action = statement.actions },
          statement.not_actions == null ? {} : { NotAction = statement.not_actions },
          { Resource = statement.resources },
          length(statement.conditions) == 0 ? {} : {
            Condition = {
              for test in distinct(statement.conditions[*].test) : test => {
                for variable, values in { for c in statement.conditions : c.variable => c.values... if c.test == test } : variable => flatten(values)
              }
            }
          }
        )
      ]
    }) if length(s.inline_policy_statements) > 0
  }

  inline_policies = merge(
    { for name, s in var.permission_sets : name => s.inline_policy if s.inline_policy != null },
    local.built_policies
  )
}

resource "aws_ssoadmin_permission_set" "this" {
  for_each = var.permission_sets

  region = var.region
  tags   = merge(var.tags, each.value.tags)

  instance_arn     = var.instance_arn
  name             = each.key
  description      = each.value.description
  session_duration = each.value.session_duration
  relay_state      = each.value.relay_state

  timeouts {
    update = each.value.timeouts.update
  }
}

# Each policy is a resource of its own, which provisions the set to its accounts after every change.
resource "aws_ssoadmin_managed_policy_attachment" "this" {
  for_each = local.managed_policies

  region = var.region

  instance_arn       = var.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.this[each.value.permission_set].arn
  managed_policy_arn = each.value.arn

  timeouts {
    create = var.permission_sets[each.value.permission_set].timeouts.create
    delete = var.permission_sets[each.value.permission_set].timeouts.delete
  }
}

resource "aws_ssoadmin_customer_managed_policy_attachment" "this" {
  for_each = local.customer_managed_policies

  region = var.region

  instance_arn       = var.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.this[each.value.permission_set].arn

  customer_managed_policy_reference {
    name = each.value.name
    path = each.value.path
  }

  timeouts {
    create = var.permission_sets[each.value.permission_set].timeouts.create
    delete = var.permission_sets[each.value.permission_set].timeouts.delete
  }
}

resource "aws_ssoadmin_permission_set_inline_policy" "this" {
  for_each = local.inline_policies

  region = var.region

  instance_arn       = var.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.this[each.key].arn
  inline_policy      = each.value

  timeouts {
    create = var.permission_sets[each.key].timeouts.create
    delete = var.permission_sets[each.key].timeouts.delete
  }
}

resource "aws_ssoadmin_permissions_boundary_attachment" "this" {
  for_each = { for name, s in var.permission_sets : name => s.permissions_boundary if s.permissions_boundary != null }

  region = var.region

  instance_arn       = var.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.this[each.key].arn

  permissions_boundary {
    managed_policy_arn = each.value.managed_policy_arn

    dynamic "customer_managed_policy_reference" {
      for_each = each.value.customer_managed_policy == null ? [] : [each.value.customer_managed_policy]

      content {
        name = customer_managed_policy_reference.value.name
        path = customer_managed_policy_reference.value.path
      }
    }
  }

  timeouts {
    create = var.permission_sets[each.key].timeouts.create
    delete = var.permission_sets[each.key].timeouts.delete
  }
}

# After the policies, so that nobody is given a set that is half built. On destroy the order turns
# round: access goes first, and no account is provisioned again for each policy that is detached.
resource "aws_ssoadmin_account_assignment" "this" {
  for_each = local.assignments

  region = var.region

  instance_arn       = var.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.this[each.value.permission_set].arn

  principal_id   = var.permission_sets[each.value.permission_set].assignments[each.value.label].principal_id
  principal_type = var.permission_sets[each.value.permission_set].assignments[each.value.label].principal_type
  target_id      = var.permission_sets[each.value.permission_set].assignments[each.value.label].accounts[each.value.account]
  target_type    = var.permission_sets[each.value.permission_set].assignments[each.value.label].target_type

  timeouts {
    create = var.permission_sets[each.value.permission_set].timeouts.create
    delete = var.permission_sets[each.value.permission_set].timeouts.delete
  }

  depends_on = [
    aws_ssoadmin_managed_policy_attachment.this,
    aws_ssoadmin_customer_managed_policy_attachment.this,
    aws_ssoadmin_permission_set_inline_policy.this,
    aws_ssoadmin_permissions_boundary_attachment.this,
  ]
}
