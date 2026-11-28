<p align="center">
  <img src="https://raw.githubusercontent.com/tf-scaleway-modules/.github/main/profile/assets/modules/tf-scaleway-container-registry-logo.png" alt="TF Scaleway Container Registry" width="600">
</p>

# Scaleway Container Registry Terraform Module

[![License: Apache 2.0][apache-shield]][apache]
[![OpenTofu | Terraform >= 1.11][terraform-badge]][terraform-url]
[![Scaleway provider ~> 2.93][scaleway-badge]][scaleway-url]
[![Latest release][release-badge]][release-url]

A Terraform/OpenTofu module for Scaleway Container Registry namespaces, private by default, with optional least-privilege pull and push identities whose API key secrets go to Secret Manager instead of the state.

## Features

- **Private by default**: a namespace is public only with `is_public = true` **and** `allow_public_namespaces = true`; the `public_namespaces` check warns
- **Map of namespaces**: one `scaleway_registry_namespace` per entry, ids and endpoints as outputs
- **Optional least-privilege access** (`iam_access`, off by default): IAM application, project-scoped policy (`ContainerRegistryReadOnly` to pull, `ContainerRegistryFullAccess` to push) and API key
- **No secret in state**: the key secret is written to a Secret Manager secret (`secret_id`); keeping it in state is an explicit opt-in
- **Plan-time guards**: validations, a precondition and warning checks (`public_namespaces`, `api_key_expiry`, `full_access_permissions`)

## Quick Start

### Prerequisites

- OpenTofu >= 1.11.0 or Terraform >= 1.11.0
- A Scaleway account with API credentials configured for the `scaleway/scaleway` provider (`~> 2.93`, the floor is set by `secret_id` of the API key, provider 2.88.0)

### Private namespace

```hcl
module "container_registry" {
  source = "git::https://github.com/tf-scaleway-modules/terraform-scaleway-container-registry.git?ref=v1.0.0"

  namespaces = {
    app = { description = "Application images" }
  }
}
```

Push and pull `${module.container_registry.namespace_endpoints["app"]}/<image>:<tag>`.

### Pull and push identities

```hcl
module "container_registry" {
  source = "git::https://github.com/tf-scaleway-modules/terraform-scaleway-container-registry.git?ref=v1.0.0"

  project_id = var.project_id
  namespaces = { app = {} }

  iam_access = {
    pull = {
      api_key = { secret_id = scaleway_secret.pull.id, expires_at = "2027-01-01T00:00:00Z" }
    }
    push = {
      permission_sets = ["ContainerRegistryFullAccess"]
      api_key         = { secret_id = scaleway_secret.push.id, expires_at = "2027-01-01T00:00:00Z" }
    }
  }
}
```

Log in with any user name (for example `nologin`) and the key secret as password, for example `podman login rg.fr-par.scw.cloud -u nologin --password-stdin`.

The permission is **project-wide**: a key can reach every namespace of the project, so use one project per trust boundary. Creating IAM objects needs organization-scoped IAM rights (`IAMApplicationManager`, `IAMPolicyManager`), close to an administrator: apply `iam_access` from a separate, gated stack.

### Public namespace (explicit opt-in)

```hcl
module "container_registry" {
  source = "git::https://github.com/tf-scaleway-modules/terraform-scaleway-container-registry.git?ref=v1.0.0"

  allow_public_namespaces = true
  namespaces              = { site = { is_public = true } }
}
```

Anyone can then pull the images without credentials.

### Destructive edits

- A change of `name` or `region` **replaces the namespace and deletes its images**. So does renaming a **map key**, even with a pinned `name` (the resource address changes). Rename a key safely with a `moved` block in the calling module:

  ```hcl
  moved {
    from = module.container_registry.scaleway_registry_namespace.this["old"]
    to   = module.container_registry.scaleway_registry_namespace.this["new"]
  }
  ```

- `ContainerRegistryFullAccess` lets a key push, overwrite and delete images, **delete namespaces and make them public**; it raises the `full_access_permissions` warning. Use it for publishing CI only.
- `expires_at` and `secret_id` of an API key are ForceNew: changing either replaces the key and writes a **new version** of the same Secret Manager secret. The old version stays enabled until you disable it; consumers must read `latest`.
- The module does not empty a namespace. Observed on fr-par (provider 2.93.0): the API accepts the deletion of a namespace that still holds images, and removes it asynchronously (status `deleting`, gone within seconds), images included.

### What lands in state

Namespace ids, names, descriptions, visibility, endpoints, IAM ids and access keys: none secret. The API key secret stays in Secret Manager when `secret_id` is set; without it the secret lands in state and needs `allow_secret_in_state = true` (`DEVIATION(terraform-security)`: `scaleway_iam_api_key` has no write-only argument). See [SECURITY.md](SECURITY.md).

### Input reference

| Input | Notes |
|-------|-------|
| `namespaces` | Map keyed by a stable reference: `name` (default: the key; 1-50 lowercase letters or digits separated by `.`, `-`, `_`), `description` (<= 255), `is_public` |
| `allow_public_namespaces` | Default `false`; required by `is_public = true` |
| `iam_access` | Map of identities: `name`, `description`, `permission_sets`, `api_key` (`description`, `expires_at`, `secret_id`, `allow_secret_in_state`); needs `project_id` |
| `project_id`, `region`, `tags` | Project (UUID), `fr-par`, `nl-ams` or `pl-waw` (`null` uses the provider defaults), `key=value` tags of the IAM objects |

Outputs: `namespace_ids`, `namespace_endpoints`, `iam_application_ids`, `iam_policy_ids`, `iam_api_key_access_keys`, `iam_api_key_secret_keys` (sensitive, only keys without `secret_id`).

## Examples

- [Minimal](./examples/minimal/) - one private namespace
- [Complete](./examples/complete/) - two namespaces, pull and push identities, keys in Secret Manager

## Compatibility

Records what was applied against a real account before each release (see [TESTING.md](TESTING.md)).

| Module | OpenTofu | Terraform | Provider | Examples applied |
|--------|----------|-----------|----------|------------------|
| 1.0.0 | 1.13.10 (validate, unit tests, integration, example); Terraform 1.17.2 validates the module and examples | 1.17.2 (validate only) | 2.93.0 | Applied 2026-11-28 in fr-par: integration fixture `owner` (private namespace, pull and push identities, keys in Secret Manager, empty second plan, destroyed, no leftover) and `examples/complete` (two namespaces, IAM, podman push with the push key, pull with the pull key, push refused with the pull key, anonymous pull refused, destroyed with an image inside, no leftover). `least` mode and public namespaces untested against a real account |

CI validates the module and every example on OpenTofu and Terraform and runs the unit suite on OpenTofu.

## Testing

See [TESTING.md](TESTING.md): `mise run test` (unit), `mise run test-integration` (real account), `mise run test-examples` (`examples/complete` with a podman pull/push smoke test).

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.11.0 |
| <a name="requirement_scaleway"></a> [scaleway](#requirement\_scaleway) | ~> 2.93 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_scaleway"></a> [scaleway](#provider\_scaleway) | ~> 2.93 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [scaleway_iam_api_key.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/iam_api_key) | resource |
| [scaleway_iam_application.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/iam_application) | resource |
| [scaleway_iam_policy.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/iam_policy) | resource |
| [scaleway_registry_namespace.this](https://registry.terraform.io/providers/scaleway/scaleway/latest/docs/resources/registry_namespace) | resource |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_allow_public_namespaces"></a> [allow\_public\_namespaces](#input\_allow\_public\_namespaces) | Allows `namespaces[*].is_public = true`: anyone can then pull the images of that namespace without credentials. Keep `false` unless the images are meant to be published. | `bool` | `false` | no |
| <a name="input_iam_access"></a> [iam\_access](#input\_iam\_access) | Optional identities to pull from or push to the registry, keyed by a stable reference (for example `pull`, `push`). Each entry creates an IAM application and a policy scoped to `project_id` (required) with `permission_sets` (`ContainerRegistryReadOnly` by default, to pull; `ContainerRegistryFullAccess`, to push, also lets the key overwrite and delete images, delete namespaces and make them public). The permission is project-wide: it cannot be limited to one namespace. `name` defaults to the key. With `api_key`, the key secret is written to the Secret Manager secret `secret_id`, so it stays out of the state; without `secret_id` it lands in the state and needs `allow_secret_in_state = true`.<br/>KEY ROTATION: `expires_at` and `secret_id` are ForceNew, so changing either replaces the key and writes a NEW VERSION of the same secret; the old version stays enabled until you disable it, and consumers must read `latest`.<br/>Creating IAM objects needs organization-scoped IAM rights: apply it from a separate, gated stack. `{}` creates nothing. | <pre>map(object({<br/>    name            = optional(string)<br/>    description     = optional(string, "Pulls from or pushes to the Container Registry of the project")<br/>    permission_sets = optional(list(string), ["ContainerRegistryReadOnly"])<br/>    api_key = optional(object({<br/>      description           = optional(string, "Container Registry access")<br/>      expires_at            = optional(string)<br/>      secret_id             = optional(string)<br/>      allow_secret_in_state = optional(bool, false)<br/>    }))<br/>  }))</pre> | `{}` | no |
| <a name="input_namespaces"></a> [namespaces](#input\_namespaces) | Map of Container Registry namespaces, keyed by a stable reference used by the outputs. `name` defaults to the key. Namespaces are private unless `is_public = true`, which also needs `allow_public_namespaces = true`.<br/>DESTRUCTIVE EDITS: a change of `name` or `region` replaces the namespace and DELETES ITS IMAGES; so does renaming the map key, even when `name` is pinned (the resource address changes). To rename a key safely, add in the calling module `moved { from = module.<name>.scaleway_registry_namespace.this["old"], to = module.<name>.scaleway_registry_namespace.this["new"] }` (one argument per line in HCL). | <pre>map(object({<br/>    name        = optional(string)<br/>    description = optional(string, "")<br/>    is_public   = optional(bool, false)<br/>  }))</pre> | `{}` | no |
| <a name="input_project_id"></a> [project\_id](#input\_project\_id) | Scaleway Project ID (UUID) in which the namespaces are created. `null` uses the default project of the provider configuration. Required when `iam_access` is set: its policies are scoped to this project. | `string` | `null` | no |
| <a name="input_region"></a> [region](#input\_region) | Scaleway region of the namespaces: `fr-par`, `nl-ams` or `pl-waw`. `null` uses the region of the provider configuration. Changing it replaces every namespace and deletes its images. | `string` | `null` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags added to the IAM applications and policies, as `key=value` strings (the namespace resource has no tags). | `list(string)` | `[]` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_iam_api_key_access_keys"></a> [iam\_api\_key\_access\_keys](#output\_iam\_api\_key\_access\_keys) | Access key of each IAM API key, keyed like `iam_access`. The secret keys are in the Secret Manager secrets `iam_access[*].api_key.secret_id`. |
| <a name="output_iam_api_key_secret_keys"></a> [iam\_api\_key\_secret\_keys](#output\_iam\_api\_key\_secret\_keys) | Secret key of the IAM API keys created without `secret_id` (`allow_secret_in_state`); keys written to Secret Manager are absent. |
| <a name="output_iam_application_ids"></a> [iam\_application\_ids](#output\_iam\_application\_ids) | ID of the IAM application of each `iam_access` entry. |
| <a name="output_iam_policy_ids"></a> [iam\_policy\_ids](#output\_iam\_policy\_ids) | ID of the IAM policy of each `iam_access` entry. |
| <a name="output_namespace_endpoints"></a> [namespace\_endpoints](#output\_namespace\_endpoints) | Registry endpoint of each namespace (`rg.<region>.scw.cloud/<name>`), the prefix of the image names to push and pull, keyed like `namespaces`. |
| <a name="output_namespace_ids"></a> [namespace\_ids](#output\_namespace\_ids) | Regional ID (`<region>/<uuid>`) of each namespace, keyed like `namespaces`. |
<!-- END_TF_DOCS -->

## License

Licensed under the Apache License, Version 2.0. See [LICENSE](LICENSE) for details.

Copyright 2026 - This module is independently maintained and not affiliated with Scaleway.

## Disclaimer

This module is provided "as is" without warranty of any kind. Always test in non-production environments first.

---

[apache-shield]: https://img.shields.io/badge/License-Apache%202.0-blue
[apache]: https://opensource.org/licenses/Apache-2.0
[terraform-badge]: https://img.shields.io/badge/OpenTofu%20%7C%20Terraform-%E2%89%A5%201.11-7B42BC
[terraform-url]: https://opentofu.org
[scaleway-badge]: https://img.shields.io/badge/Scaleway%20provider-~%3E%202.93-4F0599
[scaleway-url]: https://registry.terraform.io/providers/scaleway/scaleway/latest
[release-badge]: https://img.shields.io/github/v/release/tf-scaleway-modules/terraform-scaleway-container-registry?sort=semver&logo=github
[release-url]: https://github.com/tf-scaleway-modules/terraform-scaleway-container-registry/releases
