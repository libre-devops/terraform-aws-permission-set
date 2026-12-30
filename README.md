<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform AWS Permission Set

IAM Identity Center permission sets keyed by name, with their policies and their assignments to accounts.

[![CI](https://github.com/libre-devops/terraform-aws-permission-set/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-aws-permission-set/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-aws-permission-set?sort=semver&label=release)](https://github.com/libre-devops/terraform-aws-permission-set/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-aws-permission-set)](./LICENSE)

---

## Overview

A permission set says what people can do in an AWS account. It is a template: assigning it to an
account creates an IAM role there, with the set's policies, which the assigned people assume from
the AWS access portal or the AWS CLI. The key of the `permission_sets` map is the set's name, and
each set is built with these defaults:

| Setting | Default | Why |
|---------|---------|-----|
| `session_duration` | `PT1H` | The shortest session AWS takes. It goes up to 12 hours, `PT12H`. |
| `principal_type` of an assignment | `GROUP` | Access ends when a person leaves the group, with no change here. |

Each default can be changed. The module warns at plan when an assignment goes to a user, and when a
set has no policy and so grants nothing.

The outputs are maps. `arns`, `inline_policies`, `tags` and `permission_sets` (the full resources)
are keyed by set name. `assignments` is keyed by set name, assignment label and account label,
`<set>/<assignment>/<account>`, and says who has which set on which account.

### Before the first set

IAM Identity Center has to be there already. An organisation instance is enabled once, in the
console, from the organisation's management account, and Terraform cannot do it. An
[account instance](https://docs.aws.amazon.com/singlesignon/latest/userguide/identity-center-instances.html)
is not enough: it cannot assign access to AWS accounts. `data.aws_ssoadmin_instances` finds the
instance in the region it reads, and gives an empty list when there is none.

### Policies

A set grants what its policies grant together:

| Input | What it takes |
|-------|---------------|
| `managed_policy_arns` | AWS managed policies, by ARN. |
| `customer_managed_policies` | Policies of your own, by name and path. Each must exist, with that name and path, in every account the set is assigned to, before the assignment. |
| `inline_policy_statements` or `inline_policy` | One policy written into the set, from statements or as a whole JSON string. AWS makes it in each account. |

A set has one inline policy, of at most 32,768 bytes and at most 10,240 without white space
([quotas](https://docs.aws.amazon.com/singlesignon/latest/userguide/limits.html)).

`permissions_boundary` is the most the set can grant, whatever its policies say. It grants nothing
itself.

### Assignments

Each entry of `assignments` gives a set to one group or user, on every account in its `accounts`. The
entry and each account have a label of your choice. Terraform needs to know the labels at plan and
not the ids, so the group and the accounts can be made in the same apply. The module makes an
assignment after the set's policies are attached, and removes it before they are detached.

The management account is the exception to assigning groups:
[assign users there](https://docs.aws.amazon.com/singlesignon/latest/userguide/delegated-admin.html),
because anyone who can change a group's members can change who has access to that account. The module
still warns about them. Keep sets for that account separate too: once a set is provisioned there, a
delegated administrator cannot change it.

### Changing a set

A change to a set or its policies provisions it again to every account it is assigned to, and
Terraform waits for that. Raise `timeouts` for a set with many accounts. A new name makes a new set.

The IAM role in each account is named `AWSReservedSSO_<set>_<suffix>`. AWS deletes the role with the
set's last assignment on the account, and a later assignment makes a role with
[another suffix](https://docs.aws.amazon.com/singlesignon/latest/userguide/referencingpermissionsets.html).
A key policy or other resource policy that names the role should match it with `ArnLike` and a
wildcard in place of the suffix.

### Cost

IAM Identity Center is offered at [no extra charge](https://aws.amazon.com/iam/identity-center/faqs/).

## Azure equivalent

| Azure | AWS | Notes |
|-------|-----|-------|
| Azure role definition (built-in or custom) | Permission set | A set becomes an IAM role in each account it is assigned to. |
| Azure role assignment | Account assignment | A principal, a permission set and an account. One entry of `assignments` covers as many accounts as you name. |
| Microsoft Entra Privileged Identity Management | None | IAM Identity Center has no just-in-time elevation of its own. |
| Microsoft Entra ID users and groups | IAM Identity Center identity store | Not in this module: see [terraform-aws-identity-store](https://github.com/libre-devops/terraform-aws-identity-store). |
| Microsoft Entra enterprise applications | IAM Identity Center applications | Not in this module. |

Libre DevOps Azure module: [terraform-azurerm-role-assignment](https://github.com/libre-devops/terraform-azurerm-role-assignment).

## Usage

```hcl
data "aws_partition" "current" {}

data "aws_ssoadmin_instances" "current" {}

module "permission_sets" {
  source  = "libre-devops/permission-set/aws"
  version = "~> 6.0"

  instance_arn = one(data.aws_ssoadmin_instances.current.arns)
  tags         = module.tags.tags

  permission_sets = {
    (local.readers_set_name) = {
      managed_policy_arns = ["arn:${data.aws_partition.current.partition}:iam::aws:policy/ReadOnlyAccess"]

      assignments = {
        readers = {
          principal_id = module.identity_store.group_ids[local.readers_group_name]

          accounts = {
            dev = var.dev_account_id
            prd = var.prd_account_id
          }
        }
      }
    }
  }
}
```

A set for developers with a policy of your own, which works in one region only and can never grant
more than a boundary of your own. `not_actions` names global services, whose requests go to
`us-east-1`. List every one your people use:

```hcl
  permission_sets = {
    (local.developers_set_name) = {
      session_duration          = "PT8H"
      customer_managed_policies = [{ name = "ldo-developer", path = "/platform/" }]

      inline_policy_statements = [{
        sid         = "DenyOtherRegions"
        effect      = "Deny"
        not_actions = ["cloudfront:*", "iam:*", "organizations:*", "route53:*", "sts:*", "support:*"]
        conditions  = [{ test = "StringNotEquals", variable = "aws:RequestedRegion", values = ["eu-west-2"] }]
      }]

      permissions_boundary = {
        customer_managed_policy = { name = "ldo-boundary", path = "/platform/" }
      }
    }
  }
```

## Examples

- [`examples/minimal`](./examples/minimal) - one permission set with an AWS managed policy, and
  nobody assigned to it.
- [`examples/complete`](./examples/complete) - a set with managed and inline policies and a
  boundary, assigned to a new group, and a set with a whole inline policy.

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `assigned_to_groups` | `aws_ssoadmin_account_assignment` | Set `principal_type` to `GROUP`, so that access ends when a person leaves the group. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-aws` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, `just policy` (the Terraform policies and
their tests; needs tfpolicy), and `just docs` (the plan/apply/destroy
recipes mirror the action; `just e2e` applies an example then always destroys it, defaulting to
`minimal`, so nothing is left running). Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| _None_   |          |         |               |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Both the file and this table are reviewed
in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.

<!-- BEGIN_TF_DOCS -->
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

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [aws_ssoadmin_account_assignment.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ssoadmin_account_assignment) | resource |
| [aws_ssoadmin_customer_managed_policy_attachment.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ssoadmin_customer_managed_policy_attachment) | resource |
| [aws_ssoadmin_managed_policy_attachment.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ssoadmin_managed_policy_attachment) | resource |
| [aws_ssoadmin_permission_set.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ssoadmin_permission_set) | resource |
| [aws_ssoadmin_permission_set_inline_policy.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ssoadmin_permission_set_inline_policy) | resource |
| [aws_ssoadmin_permissions_boundary_attachment.this](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/ssoadmin_permissions_boundary_attachment) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_instance_arn"></a> [instance\_arn](#input\_instance\_arn) | ARN of the IAM Identity Center instance that holds the permission sets, by reference: one(data.aws\_ssoadmin\_instances.current.arns). It has to be an organisation instance: an account instance has no permission sets. | `string` | n/a | yes |
| <a name="input_permission_sets"></a> [permission\_sets](#input\_permission\_sets) | Permission sets to create, keyed by name. A name is 1 to 32 letters, digits and +=,.@\_-<br/>characters. A set is a template: assigning it to an account makes an IAM role there, with the<br/>set's policies, which the assigned people assume from the access portal. Changing a set or its<br/>policies provisions it again to every account it is assigned to.<br/><br/>session\_duration is how long a session in an account lasts, as an ISO 8601 duration: PT1H, the<br/>default and the shortest, to PT12H. relay\_state is the console page a session opens on (a URL<br/>in the AWS Management Console), and description takes up to 700 characters.<br/><br/>POLICIES: a set grants what its policies grant together.<br/>- managed\_policy\_arns: AWS managed policies. The ARNs must be known at plan, so build them from<br/>  data.aws\_partition and not from a resource made in the same apply.<br/>- customer\_managed\_policies: policies of your own, by name and path (/ when unset). Each must<br/>  exist, with that name and path, in every account the set is assigned to, before the<br/>  assignment.<br/>- inline\_policy\_statements: statements for the set's one inline policy. Each takes exactly one<br/>  of actions and not\_actions, with optional sid, effect (Allow), resources (["*"]) and<br/>  conditions. There is no principal: the statements apply to the role.<br/>- inline\_policy: the whole inline policy as a JSON string instead. Whether it is set must be<br/>  known at plan.<br/>An inline policy is at most 32,768 bytes, and 10,240 with white space left out.<br/><br/>permissions\_boundary is the most the set can grant, whatever its policies say. It grants<br/>nothing itself. Give managed\_policy\_arn for an AWS managed policy, or customer\_managed\_policy<br/>(name and path) for one of your own, which must exist in each account too.<br/><br/>ASSIGNMENTS: each entry gives the set to one principal on one or more accounts, keyed by a<br/>label of your choice. principal\_id is the id of a group or user in the identity store, and<br/>principal\_type is GROUP (the default) or USER. accounts holds the accounts, as a label of your<br/>choice => the 12 digits of the account id. target\_type is AWS\_ACCOUNT, the only kind there is.<br/>The labels must be known at plan; the ids need not be, so a group or an account can be made in<br/>the same apply. The module makes an assignment after the set's policies are attached and<br/>removes it before they are detached.<br/><br/>tags are added to the module's tags. timeouts go to every resource of the set that takes them:<br/>update to the set itself, create and delete to its policies and assignments. Each one left<br/>unset uses the provider's default. | <pre>map(object({<br/>    description      = optional(string)<br/>    session_duration = optional(string, "PT1H")<br/>    relay_state      = optional(string)<br/><br/>    managed_policy_arns = optional(list(string), [])<br/>    customer_managed_policies = optional(list(object({<br/>      name = string<br/>      path = optional(string, "/")<br/>    })), [])<br/><br/>    inline_policy = optional(string)<br/>    inline_policy_statements = optional(list(object({<br/>      sid         = optional(string)<br/>      effect      = optional(string, "Allow")<br/>      actions     = optional(list(string))<br/>      not_actions = optional(list(string))<br/>      resources   = optional(list(string), ["*"])<br/>      conditions = optional(list(object({<br/>        test     = string<br/>        variable = string<br/>        values   = list(string)<br/>      })), [])<br/>    })), [])<br/><br/>    permissions_boundary = optional(object({<br/>      managed_policy_arn = optional(string)<br/>      customer_managed_policy = optional(object({<br/>        name = string<br/>        path = optional(string, "/")<br/>      }))<br/>    }))<br/><br/>    assignments = optional(map(object({<br/>      principal_id   = string<br/>      principal_type = optional(string, "GROUP")<br/>      accounts       = map(string)<br/>      target_type    = optional(string, "AWS_ACCOUNT")<br/>    })), {})<br/><br/>    tags = optional(map(string), {})<br/><br/>    timeouts = optional(object({<br/>      create = optional(string)<br/>      update = optional(string)<br/>      delete = optional(string)<br/>    }), {})<br/>  }))</pre> | `{}` | no |
| <a name="input_region"></a> [region](#input\_region) | Region the IAM Identity Center instance is in. Unset means the provider's region. | `string` | `null` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags to apply to the permission sets. | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_arns"></a> [arns](#output\_arns) | Map of permission set name to ARN. |
| <a name="output_assignments"></a> [assignments](#output\_assignments) | Map of assignment to permission\_set\_arn, principal\_id, principal\_type and target\_id (the account). The key is the permission set's name, the assignment's label and the account's label, with slashes between them. |
| <a name="output_inline_policies"></a> [inline\_policies](#output\_inline\_policies) | Map of permission set name to the inline policy the module wrote, as JSON, for the sets with one. |
| <a name="output_permission_sets"></a> [permission\_sets](#output\_permission\_sets) | Map of permission set name to the full aws\_ssoadmin\_permission\_set resource. |
| <a name="output_tags"></a> [tags](#output\_tags) | Map of permission set name to the tags on the permission set. |
<!-- END_TF_DOCS -->
