## 1. Module code

- [x] 1.1 `versions.tf`: `required_version = ">= 1.11.0"`, provider `scaleway/scaleway` `~> 2.93` with the comment naming `iam_api_key.secret_id` (2.88.0), no `provider`/`backend` block; verify with `tofu init -backend=false && tofu validate`
- [x] 1.2 `variables.tf`: `project_id`, `region`, `tags`, `namespaces`, `allow_public_namespaces`, `iam_access` with every `description`, `type` and validation message of the specs; verify one rejected-input run per validation in 2.2
- [x] 1.3 `main.tf` and `locals.tf`: `scaleway_registry_namespace.this` (for_each, `is_public` precondition), `scaleway_iam_application.this`, `scaleway_iam_policy.this` (project-scoped rule), `scaleway_iam_api_key.this` (`secret_id`, `default_project_id`), with the `DEVIATION(terraform-security)` comments; verify `tofu validate`
- [x] 1.4 `checks.tf`: `public_namespaces`, `api_key_expiry`, `full_access_permissions`; verify with the check runs of 2.3
- [x] 1.5 `outputs.tf`: the 6 outputs, `iam_api_key_secret_keys` sensitive and limited to keys without `secret_id`; verify with the output runs of 2.4

## 2. Unit tests (`tests/main.tftest.hcl`, mock provider)

- [x] 2.1 Happy paths: defaults plan nothing, private namespace, explicit name, pull and push identities, key with `secret_id`, key with opt-in; verify `tofu test` passes
- [x] 2.2 One `expect_failures` run per validation and precondition (project_id, region, tags, namespace name uppercase and 51 characters, description 256, public without `allow_public_namespaces`, IAM name, permission sets `[]` and disallowed, `iam_access` without `project_id`, `expires_at`, `secret_id`, key without `secret_id` or opt-in); verify each fails for its own reason
- [x] 2.3 One `command = plan` run per check (`public_namespaces`, `api_key_expiry`, `full_access_permissions`) asserting the warning, and a clean one asserting none; verify `tofu test`
- [x] 2.4 Output runs: `namespace_ids`, `namespace_endpoints`, IAM maps, `iam_api_key_secret_keys` empty with `secret_id`; verify `tofu test`

## 3. Examples

- [x] 3.1 `examples/minimal` (`versions.tf`, `providers.tf`, `main.tf`, `outputs.tf`): one private namespace; provider block only in `providers.tf`; verify `tofu init -backend=false && tofu validate`
- [x] 3.2 `examples/complete`: namespaces (one pinned `name`), pull and push identities with keys to Secret Manager secrets, `tags` including `purpose=module-test`, names prefixed `tfmod-container-registry-it`; local state gitignored; verify `tofu validate`

## 4. Integration fixture and CI

- [x] 4.1 `tests/integration/` (`main.tf`, `providers.tf`, `variables.tf`, `versions.tf`, `outputs.tf`, `run.sh`): `source = "../.."`, private namespace, fixture-created Secret Manager secrets (complete mode), names `tfmod-container-registry-it-<suffix>`, tag `purpose=module-test`; verify `tofu init -backend=false && tofu validate`
- [x] 4.2 (P2) every podman call with `--authfile "$work/auth.json"`, `podman logout` in cleanup, auth file in the secret search, keys read from Secret Manager into 0600 files under `$work`; image-delete fallback only on namespace ids from this run's state. `run.sh` as in `scaleway-redis`: `set -euo pipefail; set +x`, trap EXIT/INT(130)/TERM(143), modes `owner`, `least` (SKIPPED when `SCW_*_LEAST` unset), `complete`; plan, apply, assertions with `scw` JSON, secret checks (key read from Secret Manager, searched with `grep -qF -f` in plan JSON, unzipped plan members, `tofu state pull`, logs; positive control first), smoke pull/push if `podman` can log in (credentials through stdin only) else API assertions, anonymous pull refused, empty second plan, destroy with image emptying fallback, leftover listing; verify `bash -n`, `shellcheck`
- [x] 4.3 `mise.toml` `[tasks.test-integration]` and test-examples (complete mode) as in redis; the `integration` workflow with the module timeout; verify `mise tasks`
- [x] 4.4 `TESTING.md` (suites, costs, image-emptying behaviour, known limitations) and `SECURITY.md` (state table, deviations, permission sets verified with `scw iam permission-set list`: `ContainerRegistryFullAccess` for the Terraform principal, `IAMApplicationManager` + `IAMPolicyManager` organization-scoped for `iam_access`, `SecretManagerSecretWrite`; CI variables protected, masked, scoped to `scaleway-sandbox`); verify they match the final behaviour

## 5. Documentation

- [x] 5.1 `README.md` like `scaleway-redis` (exact header, usage with `?ref=v1.0.0`, features, namespace replacement warning, what lands in state, compatibility table "not yet applied", exact License/Disclaimer ending, terraform-docs block); verify `pre-commit run -a` regenerates the block
- [x] 5.1b README and descriptions (P6): `moved {}` for renaming a key, key rotation (ForceNew, `latest`, disable old version), `ContainerRegistryFullAccess` can delete namespaces and flip `is_public` (also in the check message and SECURITY.md); verify by grep
- [x] 5.2 `AGENTS.md` for this module, `CHANGELOG.md` left to git-cliff; verify no redis/rdb text remains (`grep -ri redis`)

## 6. Validation (no task is done while these fail)

- [x] 6.1 `tofu fmt -check -recursive`
- [x] 6.2 `tofu init -backend=false && tofu validate` and the same with `terraform` in the root, each example and `tests/integration`
- [x] 6.3 `tflint --init && tflint --recursive`
- [x] 6.4 `tofu test`
- [x] 6.5 `mise run scan` (trivy config and fs)
- [x] 6.6 `pre-commit run -a` twice (`git add -N .` first, `git reset -q` after)
- [x] 6.7 `mise run spec-validate`

## 7. Real-account tests (Phase C, only when approved; fr-par, local state, credentials from `mise.local.toml`)

Estimated cost under EUR 0.05 and about 10 minutes: empty namespaces and IAM objects are free, a tiny pushed image costs fractions of a cent, two Secret Manager secrets exist for minutes. Prefix `tfmod-container-registry-it`, tag `purpose=module-test` where tags exist.

- [x] 7.1 `MODE=owner` and `MODE=complete tests/integration/run.sh`: private namespace created, `scw registry namespace get` assertions, key secrets read back from Secret Manager and absent from plan, state and logs, empty second plan, destroy
- [x] 7.2 Smoke: pull key pulls, pull key cannot push, push key pushes (`podman`, else API assertions stated as such); anonymous pull of the private namespace refused
- [x] 7.3 Destroy with an image in the namespace: record whether the API accepts it; otherwise `run.sh` deletes the images first; listing of namespaces, applications, policies and secrets filtered on the run name is empty
- [x] 7.4 `examples/complete`: apply, `plan -detailed-exitcode` exits 0, destroy; fill the README compatibility table (provider 2.93.0, OpenTofu 1.13.10, date); confirm the description limit and adjust the spec if the API differs

## 8. Release

- [x] 8.1 Commit subject reading as the CHANGELOG line: "Create private Scaleway Container Registry namespaces with optional least-privilege pull and push keys kept out of state"; no hand edit of CHANGELOG.md (git-cliff); first tag `v1.0.0`; archive the change and fix the TBD Purposes
