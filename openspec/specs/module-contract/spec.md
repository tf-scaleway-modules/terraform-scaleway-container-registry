# module-contract Specification

## Purpose
Defines the cross-cutting contract of the module: tool and provider floors, shared inputs, outputs and plan stability, so consumers can pin and upgrade it safely.

## Requirements

### Requirement: Tool and provider floors
The module SHALL require OpenTofu or Terraform `>= 1.11.0` and the `scaleway/scaleway` provider `~> 2.93` (floor 2.88.0, set by `scaleway_iam_api_key.secret_id`), and SHALL contain no `provider` block, no `backend` block and no CLI call.

#### Scenario: Versions pinned
- **WHEN** the module is initialised
- **THEN** `required_version` is `>= 1.11.0` and the provider constraint is `~> 2.93`

#### Scenario: No provider configuration
- **WHEN** the module files are searched for `provider` and `backend` blocks
- **THEN** none exists; examples configure the provider in `examples/<name>/providers.tf` only

### Requirement: Project validation
`project_id` SHALL default to `null` (the project of the provider configuration) and otherwise SHALL be a UUID.

#### Scenario: Invalid project
- **WHEN** `project_id = "my-project"`
- **THEN** the plan is rejected with "Project ID must be a valid UUID."

### Requirement: Region validation
`region` SHALL default to `null` (the region of the provider configuration) and otherwise SHALL be one of `fr-par`, `nl-ams`, `pl-waw`, the regions where Container Registry is offered.

#### Scenario: Unsupported region
- **WHEN** `region = "us-east"` or `"fr-par-1"`
- **THEN** the plan is rejected with "Region must be one of fr-par, nl-ams, pl-waw."

### Requirement: Tags
`tags` SHALL be a list of `key=value` strings applied to the IAM application and policy (the namespace resource has no tags).

#### Scenario: Invalid tag
- **WHEN** `tags = ["production"]`
- **THEN** the plan is rejected with "Tags must be key=value strings."

### Requirement: Outputs
The module SHALL expose `namespace_ids` and `namespace_endpoints` (maps keyed like `namespaces`), `iam_application_ids`, `iam_policy_ids`, `iam_api_key_access_keys` (maps keyed like `iam_access`) and the sensitive `iam_api_key_secret_keys`. Every output SHALL have a `description`; empty inputs yield empty maps.

#### Scenario: Default inputs
- **WHEN** the module is planned with all defaults
- **THEN** no resource is planned and every output is an empty map

#### Scenario: Namespace outputs
- **WHEN** `namespaces = { app = {} }` is applied
- **THEN** `namespace_ids["app"]` is the regional id `<region>/<uuid>` and `namespace_endpoints["app"]` is the registry endpoint of the namespace

### Requirement: Empty second plan
A second plan after apply SHALL show no change: every argument is sent in the form the server reads back (`description` as an empty string and `is_public` as an explicit boolean).

#### Scenario: Idempotent
- **WHEN** the module is applied and planned again
- **THEN** the plan reports no changes
