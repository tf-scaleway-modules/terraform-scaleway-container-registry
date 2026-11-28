# Security

## Reporting a vulnerability

Do not open a public issue. Report it privately through
[GitHub private vulnerability reporting](https://github.com/tf-scaleway-modules/terraform-scaleway-container-registry/security/advisories/new).
See the [organization security policy](https://github.com/tf-scaleway-modules/.github/blob/main/SECURITY.md)
for scope and response times.

## What lands in state

| Item | In state | In plan file | Mitigation |
|------|----------|--------------|------------|
| IAM API key secret key, with `iam_access.<k>.api_key.secret_id` (default path) | No: the provider writes it to your Secret Manager secret and does not set `secret_key` | No | Restrict read access to that secret; rotate by replacing the key |
| IAM API key secret key, without `secret_id` (`allow_secret_in_state = true`) | **Yes** (`scaleway_iam_api_key.secret_key`, sensitive) and in the sensitive output `iam_api_key_secret_keys` | Yes | `DEVIATION(terraform-security)`: `scaleway_iam_api_key` has no write-only argument (`grep WriteOnly internal/services/iam/api_key.go`, provider v2.93.0); prefer `secret_id`; encrypted remote state with restricted access; short `expires_at` |
| Namespace ids, names, descriptions, visibility, endpoints, IAM ids, access keys | Yes | Yes | Not secret |

The namespace resource has no secret argument. State must be stored encrypted with restricted access. `*.tfstate*`, `*.tfvars` and plan files must never be committed; treat saved plan files as secrets. `tests/integration/run.sh` reads the real key secrets back from Secret Manager into 0600 files and searches them in the plan JSON, every member of the unzipped plan files, the state, the outputs and the captured logs, after a positive control. podman credentials of the smoke test live in `$work/auth.json` (`--authfile`), never in `${XDG_RUNTIME_DIR}/containers/auth.json`, and are logged out and deleted with the work directory.

## Namespace exposure

- Namespaces are **private by default**. `is_public = true` is rejected unless `allow_public_namespaces = true`, and then raises the `public_namespaces` warning: anyone can pull the images without credentials. Never push secrets or proprietary code to a public namespace.
- Renaming a namespace, or its map key even with a pinned `name`, **replaces it and deletes its images**; rename a key with a `moved` block (README).

## IAM access (`iam_access`, off by default)

- One IAM application and one policy per entry, scoped to **one project** (never the organization). `ContainerRegistryReadOnly` pulls, `ContainerRegistryFullAccess` pushes, overwrites and deletes images, **deletes namespaces and can flip `is_public`** (it raises the `full_access_permissions` warning). The permission is project-wide: a key can reach every namespace of the project, so use one project per trust boundary.
- **Rotation**: `expires_at` and `secret_id` are ForceNew; changing either replaces the key and writes a new version of the same Secret Manager secret. The previous version stays enabled until the operator disables it; consumers must read `latest`.
- An API key should always set `expires_at` (the `api_key_expiry` check warns otherwise) and `secret_id`.
- **Creating IAM objects needs organization-scoped IAM rights** (`IAMApplicationManager`, `IAMPolicyManager`), close to an administrator. Apply `iam_access` from a separate, gated stack and hand the resulting `secret_id` to consumers.

## Least-privilege permission sets of the Terraform principal

Verified with `scw iam permission-set list` on 2026-11-28 (the integration run confirms them):

| Use | Permission sets | Scope |
|-----|-----------------|-------|
| Namespaces | `ContainerRegistryFullAccess` | project |
| `iam_access` | `IAMApplicationManager`, `IAMPolicyManager` | organization |
| API key written to Secret Manager | `SecretManagerSecretWrite` (the secret exists) | project |
| `tests/integration` `MODE=least` (no IAM) | `ContainerRegistryFullAccess`, plus `SecretManagerFullAccess` when the fixture creates the secret | project |

A consumer that only pulls needs `ContainerRegistryReadOnly` on the project.

## Tests

`tests/integration/run.sh` keeps credentials out of argument lists (the `scw` and `tofu` CLIs read them from the environment, podman gets the key on stdin) and searches every captured log, the destroy log included, for the key secrets, destroys on every exit path (also on SIGINT and SIGTERM), names every resource `tfmod-container-registry-it-<suffix>`, and only lists leftovers by that prefix. See [`TESTING.md`](TESTING.md).

## CI credentials

The `SCW_ACCESS_KEY`, `SCW_SECRET_KEY` and `SCW_DEFAULT_PROJECT_ID` secrets (and the optional `SCW_ACCESS_KEY_LEAST`/`SCW_SECRET_KEY_LEAST`) are secrets of the GitHub environment `scaleway-sandbox`, restricted to `main` and `v*` tags and declared only by the `integration` workflow, which never runs on pull requests. Use a dedicated sandbox project, never a production one, and rotate the keys at least yearly.
