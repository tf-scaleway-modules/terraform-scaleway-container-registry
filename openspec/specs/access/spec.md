# access Specification

## Purpose
Optional least-privilege identities to pull from or push to the registry, with the API key secret kept in Secret Manager and out of state.

## Requirements

### Requirement: Optional least-privilege identities
For each entry of `iam_access` (default `{}`, creating nothing) the module SHALL create one `scaleway_iam_application` and one `scaleway_iam_policy` with a single rule scoped to `project_ids = [project_id]` (never an organization) and `permission_set_names` from `permission_sets` (default `["ContainerRegistryReadOnly"]`; allowed `ContainerRegistryReadOnly`, `ContainerRegistryFullAccess`). The permission is project-wide: it cannot be limited to one namespace.

#### Scenario: Off by default
- **WHEN** `iam_access = {}`
- **THEN** no application, policy or API key is planned and the IAM outputs are empty maps

#### Scenario: Pull and push identities
- **WHEN** `iam_access = { pull = {}, push = { permission_sets = ["ContainerRegistryFullAccess"] } }` and `project_id` is set
- **THEN** two applications and two policies are planned, `pull` with `ContainerRegistryReadOnly` and `push` with `ContainerRegistryFullAccess`, on that project

#### Scenario: Project required
- **WHEN** `iam_access` is not empty and `project_id` is null
- **THEN** the plan is rejected with "iam_access requires project_id: the policy is scoped to one project."

#### Scenario: Disallowed permission set
- **WHEN** `permission_sets = ["AllProductsFullAccess"]` or `[]`
- **THEN** the plan is rejected with "permission_sets must be a non-empty list of ContainerRegistryReadOnly or ContainerRegistryFullAccess."

#### Scenario: Invalid name
- **WHEN** an entry has `name = ""` or a name longer than 64 characters
- **THEN** the plan is rejected with "iam_access names must be 1-64 characters."

### Requirement: API key without secret in state
When an entry sets `api_key`, the module SHALL create one `scaleway_iam_api_key` for its application with `description`, `expires_at` (UTC `YYYY-MM-DDTHH:MM:SSZ`, or null), `default_project_id = project_id` and `secret_id`. With `secret_id` (UUID or `<region>/<uuid>` of a Secret Manager secret the caller owns) the provider stores the secret key as a version of that secret and the module SHALL NOT store it in state; its entry in `iam_api_key_secret_keys` is then absent.

#### Scenario: Key stored in Secret Manager
- **WHEN** `iam_access.push.api_key = { secret_id = "fr-par/<uuid>" }`
- **THEN** an API key with that `secret_id` is planned and `iam_api_key_secret_keys` has no `push` entry

#### Scenario: Invalid secret ID
- **WHEN** `api_key.secret_id = "my-secret"`
- **THEN** the plan is rejected with "secret_id must be a UUID or <region>/<uuid>."

#### Scenario: Invalid expiry
- **WHEN** `api_key.expires_at = "next year"`
- **THEN** the plan is rejected with "expires_at must be a UTC timestamp YYYY-MM-DDTHH:MM:SSZ."

### Requirement: Secret key in state is an explicit opt-in
Without `secret_id` the API key secret lands in state; the module SHALL accept it only with `api_key.allow_secret_in_state = true` (`DEVIATION(terraform-security)`: `scaleway_iam_api_key` has no write-only argument) and then expose it in the sensitive output `iam_api_key_secret_keys`.

#### Scenario: Refused by default
- **WHEN** `iam_access.pull.api_key = {}`
- **THEN** the plan is rejected with "An API key without secret_id stores its secret in state: set allow_secret_in_state = true to accept it, or give a Secret Manager secret_id."

#### Scenario: Accepted opt-in
- **WHEN** `iam_access.pull.api_key = { allow_secret_in_state = true }`
- **THEN** the API key is planned and `iam_api_key_secret_keys["pull"]` is a sensitive value

### Requirement: IAM warnings
The module SHALL declare `check` blocks that warn without blocking: `api_key_expiry` (an API key without `expires_at`) and `full_access_permissions` (`ContainerRegistryFullAccess` granted: it can push, overwrite and delete images, delete namespaces and make a namespace public).

#### Scenario: Key without expiry
- **WHEN** an entry sets `api_key` with `expires_at = null`
- **THEN** the `api_key_expiry` check reports "An API key never expires: set expires_at and rotate it."

#### Scenario: Full access
- **WHEN** an entry grants `ContainerRegistryFullAccess`
- **THEN** the `full_access_permissions` check reports "ContainerRegistryFullAccess lets the key push, overwrite and delete images, delete namespaces and make a namespace public: use it only for CI that publishes, and ContainerRegistryReadOnly to pull."

#### Scenario: Read-only key with expiry is silent
- **WHEN** every entry is read-only and every key has `expires_at`
- **THEN** neither check reports anything

### Requirement: Organization-scoped rights documented
`iam_access` creates IAM objects, which requires organization-scoped IAM permissions (`IAMApplicationManager`, `IAMPolicyManager`). The README and `SECURITY.md` SHALL state it and recommend applying `iam_access` from a separate, gated stack.

#### Scenario: Documentation
- **WHEN** a reader looks up `iam_access`
- **THEN** the rights needed and the separate-stack recommendation are stated

### Requirement: Key rotation documented
`expires_at` and `secret_id` of an API key are ForceNew: changing either replaces the key, and each new key is written as a new version of the same Secret Manager secret, leaving the previous version enabled. The README, the `iam_access` description and `SECURITY.md` SHALL state that consumers must read the `latest` version and that the old version must be disabled by the operator.

#### Scenario: Documentation
- **WHEN** a reader looks up key rotation
- **THEN** the replacement, the new secret version, reading `latest` and disabling the old version are stated
