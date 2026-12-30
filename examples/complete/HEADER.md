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
