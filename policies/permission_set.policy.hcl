# The default of this module's account assignments: access goes to groups. In an HCP Terraform or Terraform Enterprise
# policy set it checks every aws_ssoadmin_account_assignment in a plan, whichever module or resource block it comes from.
policy {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.0.0, < 7.0.0"
    }
  }
}

resource_policy "aws_ssoadmin_account_assignment" "assigned_to_groups" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.principal_type == "GROUP"
    error_message = "Set principal_type to GROUP, so that access ends when a person leaves the group. The management account is the exception: assign users there, because anyone who can change a group's members can change who has access to that account."
  }
}
