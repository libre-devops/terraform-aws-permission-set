output "arns" {
  description = "Map of permission set name to ARN."
  value       = { for name, s in aws_ssoadmin_permission_set.this : name => s.arn }
}

output "assignments" {
  description = "Map of assignment to permission_set_arn, principal_id, principal_type and target_id (the account). The key is the permission set's name, the assignment's label and the account's label, with slashes between them."
  value = {
    for key, a in aws_ssoadmin_account_assignment.this : key => {
      permission_set_arn = a.permission_set_arn
      principal_id       = a.principal_id
      principal_type     = a.principal_type
      target_id          = a.target_id
    }
  }
}

output "inline_policies" {
  description = "Map of permission set name to the inline policy the module wrote, as JSON, for the sets with one."
  value       = { for name, p in aws_ssoadmin_permission_set_inline_policy.this : name => p.inline_policy }
}

output "permission_sets" {
  description = "Map of permission set name to the full aws_ssoadmin_permission_set resource."
  value       = aws_ssoadmin_permission_set.this
}

output "tags" {
  description = "Map of permission set name to the tags on the permission set."
  value       = { for name, s in aws_ssoadmin_permission_set.this : name => s.tags }
}
