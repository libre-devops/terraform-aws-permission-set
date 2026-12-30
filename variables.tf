variable "instance_arn" {
  description = "ARN of the IAM Identity Center instance that holds the permission sets, by reference: one(data.aws_ssoadmin_instances.current.arns). It has to be an organisation instance: an account instance has no permission sets."
  type        = string

  validation {
    condition     = can(regex("^arn:aws[a-z-]*:sso:::instance/(sso)?ins-[a-zA-Z0-9-.]{16}$", var.instance_arn))
    error_message = "instance_arn must be the ARN of an IAM Identity Center instance, such as arn:aws:sso:::instance/ssoins-1234567890abcdef. A null from data.aws_ssoadmin_instances means that there is no instance in the Region it reads."
  }
}

variable "permission_sets" {
  description = <<-EOT
    Permission sets to create, keyed by name. A name is 1 to 32 letters, digits and +=,.@_-
    characters. A set is a template: assigning it to an account makes an IAM role there, with the
    set's policies, which the assigned people assume from the access portal. Changing a set or its
    policies provisions it again to every account it is assigned to.

    session_duration is how long a session in an account lasts, as an ISO 8601 duration: PT1H, the
    default and the shortest, to PT12H. relay_state is the console page a session opens on (a URL
    in the AWS Management Console), and description takes up to 700 characters.

    POLICIES: a set grants what its policies grant together.
    - managed_policy_arns: AWS managed policies. The ARNs must be known at plan, so build them from
      data.aws_partition and not from a resource made in the same apply.
    - customer_managed_policies: policies of your own, by name and path (/ when unset). Each must
      exist, with that name and path, in every account the set is assigned to, before the
      assignment.
    - inline_policy_statements: statements for the set's one inline policy. Each takes exactly one
      of actions and not_actions, with optional sid, effect (Allow), resources (["*"]) and
      conditions. There is no principal: the statements apply to the role.
    - inline_policy: the whole inline policy as a JSON string instead. Whether it is set must be
      known at plan.
    An inline policy is at most 32,768 bytes, and 10,240 with white space left out.

    permissions_boundary is the most the set can grant, whatever its policies say. It grants
    nothing itself. Give managed_policy_arn for an AWS managed policy, or customer_managed_policy
    (name and path) for one of your own, which must exist in each account too.

    ASSIGNMENTS: each entry gives the set to one principal on one or more accounts, keyed by a
    label of your choice. principal_id is the id of a group or user in the identity store, and
    principal_type is GROUP (the default) or USER. accounts holds the accounts, as a label of your
    choice => the 12 digits of the account id. target_type is AWS_ACCOUNT, the only kind there is.
    The labels must be known at plan; the ids need not be, so a group or an account can be made in
    the same apply. The module makes an assignment after the set's policies are attached and
    removes it before they are detached.

    tags are added to the module's tags. timeouts go to every resource of the set that takes them:
    update to the set itself, create and delete to its policies and assignments. Each one left
    unset uses the provider's default.
  EOT
  type = map(object({
    description      = optional(string)
    session_duration = optional(string, "PT1H")
    relay_state      = optional(string)

    managed_policy_arns = optional(list(string), [])
    customer_managed_policies = optional(list(object({
      name = string
      path = optional(string, "/")
    })), [])

    inline_policy = optional(string)
    inline_policy_statements = optional(list(object({
      sid         = optional(string)
      effect      = optional(string, "Allow")
      actions     = optional(list(string))
      not_actions = optional(list(string))
      resources   = optional(list(string), ["*"])
      conditions = optional(list(object({
        test     = string
        variable = string
        values   = list(string)
      })), [])
    })), [])

    permissions_boundary = optional(object({
      managed_policy_arn = optional(string)
      customer_managed_policy = optional(object({
        name = string
        path = optional(string, "/")
      }))
    }))

    assignments = optional(map(object({
      principal_id   = string
      principal_type = optional(string, "GROUP")
      accounts       = map(string)
      target_type    = optional(string, "AWS_ACCOUNT")
    })), {})

    tags = optional(map(string), {})

    timeouts = optional(object({
      create = optional(string)
      update = optional(string)
      delete = optional(string)
    }), {})
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for name in keys(var.permission_sets) : can(regex("^[A-Za-z0-9_+=,.@-]{1,32}$", name))])
    error_message = "Each permission set name must be 1 to 32 letters, digits and +=,.@_- characters."
  }

  validation {
    condition     = alltrue([for s in values(var.permission_sets) : s.description == null ? true : can(regex("^[\\t\\n\\r -~\\x{A1}-\\x{FF}]{1,700}$", s.description))])
    error_message = "description must be 1 to 700 characters. AWS takes ASCII and Latin-1 characters only, so no curly quotes, long dashes or emoji."
  }

  validation {
    condition = alltrue([
      for s in values(var.permission_sets) : can(regex("^-?PT?[0-9]", s.session_duration)) && can(regex("^-?P([0-9]+Y)?([0-9]+M)?([0-9]+[DW])?(T([0-9]+H)?([0-9]+M)?([0-9]+(\\.[0-9]+)?S)?)?$", s.session_duration))
    ])
    error_message = "session_duration must be an ISO 8601 duration, such as PT1H, PT8H or PT1H30M. AWS takes from one hour to 12 hours."
  }

  validation {
    condition     = alltrue(flatten([for s in values(var.permission_sets) : [for arn in s.managed_policy_arns : can(regex("^arn:aws[a-z-]*:iam::aws:policy/.+$", arn))]]))
    error_message = "managed_policy_arns takes AWS managed policies only (arn:aws:iam::aws:policy/...). Give a policy of your own by name and path, in customer_managed_policies."
  }

  validation {
    condition = alltrue(flatten([
      for s in values(var.permission_sets) : [
        for p in concat(s.customer_managed_policies, try(s.permissions_boundary.customer_managed_policy, null) == null ? [] : [s.permissions_boundary.customer_managed_policy]) :
        can(regex("^[A-Za-z0-9_+=,.@-]{1,128}$", p.name)) && can(regex("^(/[A-Za-z0-9.,+@=_-]+)*/$", p.path))
      ]
    ]))
    error_message = "A customer managed policy is given by its name (1 to 128 letters, digits and +=,.@_- characters, not an ARN) and its path, which begins and ends with a slash."
  }

  validation {
    condition     = alltrue([for s in values(var.permission_sets) : !(s.inline_policy != null && length(s.inline_policy_statements) > 0)])
    error_message = "Set inline_policy or inline_policy_statements on a permission set, not both: a set has one inline policy."
  }

  validation {
    condition     = alltrue([for s in values(var.permission_sets) : s.inline_policy == null ? true : can(jsondecode(s.inline_policy).Statement)])
    error_message = "inline_policy must be a JSON policy document with a Statement (use jsonencode, or the json of an aws_iam_policy_document)."
  }

  validation {
    condition     = alltrue(flatten([for s in values(var.permission_sets) : [for statement in s.inline_policy_statements : contains(["Allow", "Deny"], statement.effect) && length(statement.resources) > 0]]))
    error_message = "Each inline_policy_statements entry needs effect Allow or Deny, and at least one resource."
  }

  validation {
    condition = alltrue(flatten([
      for s in values(var.permission_sets) : [
        for statement in s.inline_policy_statements : (statement.actions == null) != (statement.not_actions == null) && try(length(statement.actions), length(statement.not_actions), 0) > 0
      ]
    ]))
    error_message = "Each inline_policy_statements entry needs exactly one of actions and not_actions, with at least one action in it."
  }

  validation {
    condition     = alltrue([for s in values(var.permission_sets) : s.permissions_boundary == null ? true : (s.permissions_boundary.managed_policy_arn == null) != (s.permissions_boundary.customer_managed_policy == null)])
    error_message = "permissions_boundary needs exactly one of managed_policy_arn and customer_managed_policy."
  }

  validation {
    condition     = alltrue([for s in values(var.permission_sets) : try(s.permissions_boundary.managed_policy_arn, null) == null ? true : can(regex("^arn:aws[a-z-]*:iam::aws:policy/.+$", s.permissions_boundary.managed_policy_arn))])
    error_message = "permissions_boundary.managed_policy_arn takes an AWS managed policy (arn:aws:iam::aws:policy/...). Give a policy of your own in customer_managed_policy."
  }

  validation {
    condition     = alltrue(flatten([for s in values(var.permission_sets) : [for a in values(s.assignments) : contains(["USER", "GROUP"], a.principal_type)]]))
    error_message = "An assignment's principal_type must be USER or GROUP."
  }

  validation {
    condition     = alltrue(flatten([for s in values(var.permission_sets) : [for a in values(s.assignments) : a.target_type == "AWS_ACCOUNT"]]))
    error_message = "An assignment's target_type must be AWS_ACCOUNT."
  }

  validation {
    condition     = alltrue(flatten([for s in values(var.permission_sets) : [for a in values(s.assignments) : length(a.accounts) > 0]]))
    error_message = "An assignment needs at least one account in accounts, as a label of your choice => the account id."
  }

  validation {
    condition     = alltrue(flatten([for s in values(var.permission_sets) : [for a in values(s.assignments) : [for id in values(a.accounts) : can(regex("^[0-9]{12}$", id))]]]))
    error_message = "Each account in an assignment's accounts must be the 12 digits of an AWS account id, as a string."
  }

  # AWS takes a set, a principal and an account once, and says so only at apply.
  validation {
    condition     = alltrue(flatten([for s in values(var.permission_sets) : [for a in values(s.assignments) : length(distinct(values(a.accounts))) == length(a.accounts)]]))
    error_message = "An assignment has the same account id under two labels in accounts. Each account goes in once."
  }
}

variable "region" {
  description = "Region the IAM Identity Center instance is in. Unset means the provider's region."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags to apply to the permission sets."
  type        = map(string)
  default     = {}
  nullable    = false
}
