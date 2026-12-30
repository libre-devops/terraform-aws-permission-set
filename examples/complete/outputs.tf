output "arns" {
  description = "Map of permission set name to ARN."
  value       = module.permission_sets.arns
}

output "assignment_keys" {
  description = "The assignments made: the permission set's name, the assignment's label and the account's label, with slashes between them."
  value       = keys(module.permission_sets.assignments)
}

output "inline_policies" {
  description = "Map of permission set name to the inline policy the module wrote."
  value       = module.permission_sets.inline_policies
}
