# check blocks run after every plan and apply and emit a warning (without blocking) when an
# invariant is violated. They are the place to enforce module-wide consistency.

# The module does nothing without at least one permission set.
check "has_permission_sets" {
  assert {
    condition     = length(var.permission_sets) > 0
    error_message = "No permission sets were supplied, so this module creates nothing."
  }
}

# Access given to a group ends when somebody leaves the group.
check "assigned_to_groups" {
  assert {
    condition     = alltrue(flatten([for s in values(var.permission_sets) : [for a in values(s.assignments) : a.principal_type == "GROUP"]]))
    error_message = "An assignment has principal_type = USER, so one person keeps the access until somebody removes it here. Assign a group. The management account is the exception: assign users there, because anyone who can change a group's members can change who has access to that account."
  }
}

# A permissions boundary limits what the policies grant and grants nothing itself.
check "permission_sets_grant_something" {
  assert {
    condition     = alltrue([for s in values(var.permission_sets) : length(s.managed_policy_arns) + length(s.customer_managed_policies) + length(s.inline_policy_statements) > 0 || s.inline_policy != null])
    error_message = "A permission set has no managed policy, customer managed policy or inline policy, so it grants nothing to the people it is assigned to."
  }
}
