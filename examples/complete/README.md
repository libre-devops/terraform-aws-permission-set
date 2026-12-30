<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

Two permission sets. The first has AWS managed policies, an inline policy built from a statement, a
permissions boundary, sessions of two hours that open on the S3 console, and an assignment: a new
group is given the set on the account the example runs in. The group has no members, so nobody gets
in. The second has a whole inline policy as JSON and no assignment. The environment comes from the
Terraform workspace (`terraform.workspace`), not a variable. Run it with `just e2e complete`, which
applies the stack then always destroys it.

It needs an organisation instance of IAM Identity Center in the example's region (`loc`), and
credentials for the organisation's management account or its delegated administrator account. The
sets, the group and the assignment cost nothing.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

# The organisation's IAM Identity Center instance, in the provider's region.
data "aws_ssoadmin_instances" "current" {}

locals {
  region = lookup(var.regions, var.loc, "eu-west-2")

  group_name       = "${var.short}-${terraform.workspace}-complete-readers"
  readers_set_name = "${var.short}-${terraform.workspace}-complete-readers"
  billing_set_name = "${var.short}-${terraform.workspace}-complete-billing"
}

module "tags" {
  source  = "libre-devops/tags/aws"
  version = "~> 6.0"

  environment = "prd"
  cost_centre = "1888/67"
  owner       = "platform@example.com"

  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo

  additional_tags = {
    Application = "terraform-aws-permission-set"
    ManagedBy   = "Terraform"
  }
}

# The group that is given the first set. It has no members, so nobody gets in.
module "identity_store" {
  # Pinned to a commit until the first release of the module is on the Terraform Registry.
  source = "git::https://github.com/libre-devops/terraform-aws-identity-store.git?ref=c7768a5159001c0298f6d54af2c5ec79944243b6"

  identity_store_id = one(data.aws_ssoadmin_instances.current.identity_store_ids)
  region            = local.region

  groups = {
    (local.group_name) = {
      description = "The readers of the terraform-aws-permission-set complete example."
    }
  }
}

# Complete call: a set with every kind of policy that needs nothing in the account first, assigned
# to a group, and a set with a whole inline policy.
module "permission_sets" {
  source = "../../"

  instance_arn = one(data.aws_ssoadmin_instances.current.arns)
  region       = local.region
  tags         = module.tags.tags

  permission_sets = {
    # Reads the account, and cannot delete from S3 whatever policy is added to it later. The
    # boundary is the most it can grant. A session lasts two hours and opens on the S3 console.
    (local.readers_set_name) = {
      description      = "Reads the account. Cannot delete S3 buckets or objects."
      session_duration = "PT2H"
      relay_state      = "https://${local.region}.console.aws.amazon.com/s3/"

      managed_policy_arns = [
        "arn:${data.aws_partition.current.partition}:iam::aws:policy/ReadOnlyAccess",
        "arn:${data.aws_partition.current.partition}:iam::aws:policy/job-function/ViewOnlyAccess",
      ]

      inline_policy_statements = [{
        sid     = "DenyS3Deletes"
        effect  = "Deny"
        actions = ["s3:DeleteBucket", "s3:DeleteObject*"]
      }]

      permissions_boundary = {
        managed_policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/PowerUserAccess"
      }

      # The group is made in this same apply: the labels are what Terraform needs to know at plan.
      assignments = {
        readers = {
          principal_id = module.identity_store.group_ids[local.group_name]
          accounts     = { this = data.aws_caller_identity.current.account_id }
        }
      }

      tags = { Access = "Read" }
    }

    # The whole inline policy as JSON. Nobody is assigned to this set.
    (local.billing_set_name) = {
      description = "Reads costs and budgets."

      inline_policy = jsonencode({
        Version = "2012-10-17"
        Statement = [{
          Sid      = "ReadCostsAndBudgets"
          Effect   = "Allow"
          Action   = ["ce:Get*", "ce:Describe*", "budgets:ViewBudget"]
          Resource = "*"
        }]
      })
    }
  }
}
```

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | >= 6.0.0, < 7.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_aws"></a> [aws](#provider\_aws) | >= 6.0.0, < 7.0.0 |

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_identity_store"></a> [identity\_store](#module\_identity\_store) | git::https://github.com/libre-devops/terraform-aws-identity-store.git | c7768a5159001c0298f6d54af2c5ec79944243b6 |
| <a name="module_permission_sets"></a> [permission\_sets](#module\_permission\_sets) | ../../ | n/a |
| <a name="module_tags"></a> [tags](#module\_tags) | libre-devops/tags/aws | ~> 6.0 |

## Resources

| Name | Type |
| ---- | ---- |
| [aws_caller_identity.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/caller_identity) | data source |
| [aws_partition.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/partition) | data source |
| [aws_ssoadmin_instances.current](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/data-sources/ssoadmin_instances) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_deployed_branch"></a> [deployed\_branch](#input\_deployed\_branch) | Git branch the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_branch. | `string` | `""` | no |
| <a name="input_deployed_repo"></a> [deployed\_repo](#input\_deployed\_repo) | Repository URL the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_repo. | `string` | `""` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short AWS region code used in resource names (for example euw2). | `string` | `"euw2"` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to AWS region names. | `map(string)` | <pre>{<br/>  "eun1": "eu-north-1",<br/>  "euw1": "eu-west-1",<br/>  "euw2": "eu-west-2",<br/>  "use1": "us-east-1"<br/>}</pre> | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_arns"></a> [arns](#output\_arns) | Map of permission set name to ARN. |
| <a name="output_assignment_keys"></a> [assignment\_keys](#output\_assignment\_keys) | The assignments made: the permission set's name, the assignment's label and the account's label, with slashes between them. |
| <a name="output_inline_policies"></a> [inline\_policies](#output\_inline\_policies) | Map of permission set name to the inline policy the module wrote. |
<!-- END_TF_DOCS -->
