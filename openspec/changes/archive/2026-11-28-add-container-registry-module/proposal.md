## Why

Teams need one reviewed, secure-by-default way to create Scaleway Container Registry namespaces, next to the other `scaleway-*` modules. Hand-written `scaleway_registry_namespace` code tends to leave namespaces public by accident, and the push and pull credentials end up as long-lived API keys whose secret sits in state.

## What Changes

First release, semver **major 1.0.0** (initial release, `terraform-versioning`); nothing existing changes.

- `namespaces`: map of `scaleway_registry_namespace.this` (for_each), keyed by a stable reference; `name` (default: the key), `description`, `is_public` (default `false`). Module-level `project_id` and `region`.
- Private by default. `is_public = true` is an explicit opt-in that also needs the module-level `allow_public_namespaces = true`, and raises the `public_namespaces` check warning.
- `iam_access` (map, empty by default, creates nothing): per entry one IAM application, one policy scoped to `project_id` with `ContainerRegistryReadOnly` (default, pull) or `ContainerRegistryFullAccess` (push), and optionally one API key whose secret key is written to a Secret Manager secret (`secret_id`, provider >= 2.88) so it stays out of state. Without `secret_id` the key reaches state only with `allow_secret_in_state = true` (`DEVIATION(terraform-security)`).
- Outputs: `namespace_ids`, `namespace_endpoints`, `iam_application_ids`, `iam_policy_ids`, `iam_api_key_access_keys`, `iam_api_key_secret_keys` (sensitive, only the opt-in entries).
- Not exposed: the `scaleway_registry_image` and `scaleway_registry_image_tag` data sources (images are pushed by CI, not managed here) and retention (the provider has no such argument).
- Testing: unit suite (mock provider), integration fixture `tests/integration/` with `run.sh` (modes `owner`, `least`, `complete`), examples, `TESTING.md`, `SECURITY.md`, README compatibility table.
- State: no secret unless the explicit opt-in is used (see design).

## Capabilities

### New Capabilities

- `module-contract`: tool and provider floors, no provider/backend block, project and region validation, tags, outputs, sensitive outputs, empty second plan.
- `namespaces`: the map of private-by-default namespaces, name and description validation, public opt-in and warning, endpoints.
- `access`: optional least-privilege IAM application, project-scoped policy and API key, Secret Manager delivery of the key, explicit state opt-in, IAM warnings.

### Modified Capabilities

None.

## Impact

- New HCL in the repo root (`versions.tf`, `variables.tf`, `main.tf`, `outputs.tf`, `checks.tf`), `tests/main.tftest.hcl`, `examples/minimal`, `examples/complete`, README.
- Depends on provider `scaleway/scaleway ~> 2.93` (floor 2.88.0, `iam_api_key.secret_id`) and OpenTofu/Terraform >= 1.11.0.
- A real-account test (Phase C, fr-par) creates namespaces (free when empty; stored images are billed per GB), IAM objects (free) and a Secret Manager secret (billed per secret per month, fractions of a cent for the run).
- Standards applied: `quality-simplicity`, `quality-efficiency`, `quality-security`, `quality-production-readiness`, `terraform-providers`, `terraform-security`, `terraform-versioning`.
