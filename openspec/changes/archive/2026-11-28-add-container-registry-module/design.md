## Context

New module in the `scaleway-*` family (architecture of `scaleway-redis`, IAM access modelled on `scaleway-gen-ai`, maps of resources as in `scaleway-serverless`). See proposal.md for motivation. Standards applied: `quality-simplicity`, `quality-efficiency`, `quality-security`, `quality-production-readiness`, `terraform-providers` (`~>` floor), `terraform-security` (private by default, secrets outside state, `check` for risky-but-legal), `terraform-versioning` (initial 1.0.0).

## Goals / Non-Goals

**Goals:** private namespaces by default, public visibility an explicit and warned opt-in, optional pull and push identities whose key secret never needs to be in state, an empty second plan, a small input surface (5 inputs besides the two maps).

**Non-Goals:** the `scaleway_registry_image` and `scaleway_registry_image_tag` data sources (read-only lookups of images pushed by CI; no module output needs them), image retention or cleanup (the provider has no argument, checked in `/internal/services/registry` at v2.93.0), namespace-scoped IAM (Scaleway permission sets are project-wide), creating the Secret Manager secret (owned by the caller, as in `scaleway-gen-ai`), pushing images.

## Decisions

### Resources and arguments (provider `scaleway/scaleway`, floor `~> 2.93`, hard floor 2.88.0)

Verified in the provider source at v2.93.0 (`internal/services/registry/namespace.go`, `internal/services/iam/api_key.go`).

| Resource | Arguments used | Notes |
|---|---|---|
| `scaleway_registry_namespace.this` (for_each) | `name` (Required, **ForceNew**), `description`, `is_public`, `region`, `project_id` | present since the first provider releases; read-only `endpoint`, `id` (`<region>/<uuid>`), `organization_id`. `description` and `is_public` update in place (`UpdateNamespace`); `region` and `project_id` come from the regional/project schema (ForceNew) |
| `scaleway_iam_application.this` (for_each) | `name`, `description`, `tags` | |
| `scaleway_iam_policy.this` (for_each) | `name`, `description`, `tags`, `application_id`, `rule { project_ids, permission_set_names }` | |
| `scaleway_iam_api_key.this` (for_each, only entries with `api_key`) | `application_id`, `description`, `expires_at`, `default_project_id`, `secret_id` | **`secret_id` introduced in 2.88.0**: the lowest version with every argument used; `~> 2.93` is the version the module is verified on (same as `scaleway-gen-ai`) |

Data sources `scaleway_registry_image` and `scaleway_registry_image_tag` exist (`image_data_source.go`, `tag_data_source.go`: name, size, visibility, tags, digest) but are not exposed: the module does not manage images and a consumer can use them directly with the namespace id. Namespace `tags` do not exist in the schema, so `tags` apply to the IAM objects only.

### Inputs (7)

`project_id` (null = provider default; UUID; required when `iam_access` is not empty), `region` (null = provider default; `fr-par`, `nl-ams`, `pl-waw`, verified with `scw registry namespace list region=<r>`: the CLI lists exactly these three, `xx-yyy` is "unknown region"), `tags`, `namespaces`, `allow_public_namespaces` (default `false`), `iam_access`. `namespaces`: `map(object({ name = optional(string), description = optional(string, ""), is_public = optional(bool, false) }))`. `iam_access`: `map(object({ name = optional(string), description = optional(string, "Pulls from or pushes to the Container Registry of the project"), permission_sets = optional(list(string), ["ContainerRegistryReadOnly"]), api_key = optional(object({ description, expires_at, secret_id, allow_secret_in_state = optional(bool, false) })) }))`; `name` defaults to the key. Map keys are the stable references of the outputs.

### Validations (variable-level, each with a scenario in the specs)

`project_id` UUID; `region` in the three regions; `tags` `key=value`; namespace name `^[a-z0-9]+([._-][a-z0-9]+)*$` and length <= 50 (the API message "at least one lowercase, alpha-numeric characters, optionally separated by periods, dashes or underscores" and a probe on fr-par: 50 passes name validation, 51 fails with a `max` error); `description` <= 255 characters (probed on fr-par in Phase C: 255 accepted, 256 rejected); IAM `name` 1-64 characters; `permission_sets` non-empty and within the two allowed names (verified with `scw iam permission-set list`: `ContainerRegistryReadOnly` "Read access to Container Registry", `ContainerRegistryFullAccess` "Full access to Container Registry", both scope `projects`); `expires_at` UTC timestamp; `secret_id` UUID or `<region>/<uuid>`; `iam_access` needs `project_id`; key without `secret_id` needs `allow_secret_in_state`.

### Preconditions and checks

- Precondition on `scaleway_registry_namespace.this`: `is_public` requires `allow_public_namespaces` (explicit opt-in, as `allow_public_access` in `scaleway-redis`).
- Checks (warnings, plan-time): `public_namespaces` (any public namespace), `api_key_expiry` (key without `expires_at`), `full_access_permissions` (`ContainerRegistryFullAccess` granted). All three depend on input values only, so `command = plan` unit runs work.

### What lands in state

Namespace id, name, description, visibility, endpoint (`rg.<region>.scw.cloud/<name>`, not secret), IAM ids, access keys, `expires_at`. **API key secret key**: with `secret_id` the provider writes it to the caller's Secret Manager secret and does not set it in state (`api_key.go`: `secret_id` branch; the attribute `secret_key` is Sensitive but not WriteOnly: `grep WriteOnly internal/services/iam/api_key.go` finds nothing). Without `secret_id` it is in state (sensitive) and in the sensitive output; this needs `allow_secret_in_state = true`. `DEVIATION(terraform-security)`: no write-only path exists for `scaleway_iam_api_key`; mitigated by the Secret Manager default, the explicit opt-in and the expiry warning. No random sentinel can be chosen for a server-generated key, so the integration run reads the real secret key back from Secret Manager (`scw secret version access`) and searches it in the plan JSON, every member of the unzipped plan file, `tofu state pull`, the logs and the outputs, with a positive control.

### Perpetual diff

`description` is sent as `""` (default) and read back as `""`; `is_public` is always sent (`false` default); `name` is sent (key by default); `region` and `project_id` are null-or-given and computed otherwise. Namespace id is regional and `application_id` references are provider ids: nothing is compared in another form. `scaleway_iam_api_key.expires_at` is sent as given and read back as UTC `Z`; the validation enforces that exact form. Confirmed by the empty second plan of the real test.

### Replacement and data safety

`name` is ForceNew: renaming a namespace (or changing the map key when `name` is not set) replaces it and **deletes its images**. Mitigations: `name` can be pinned independently of the key; the README and the `namespaces` description say so; the provider plan shows `forces replacement`. Renaming a map key changes the resource address and replaces the namespace even with a pinned `name`: the README documents a `moved {}` block for it. `lifecycle.prevent_destroy` cannot be driven by a variable, so no in-module hard block (`DEVIATION(terraform-security)`: listed in SECURITY.md; consumers use `prevent_destroy` in their own stack or a plan-time policy). Destroy of a namespace holding images: the provider calls `DeleteNamespace` without emptying it; whether the API accepts it is verified in Phase C and the test handles both outcomes (below).

### Key rotation

`expires_at` and `secret_id` are ForceNew (`api_key.go`): changing them replaces the key, the provider writes the new secret as a new version of the same Secret Manager secret, and the old version stays enabled. Consumers read `latest`; the operator disables the old version. Documented in the `iam_access` description, README and SECURITY.md. `ContainerRegistryFullAccess` can also delete namespaces and flip `is_public`; the `full_access_permissions` warning and SECURITY.md say so.

### Migration

First release: no state to migrate, no `moved` blocks.

### Outputs (6)

`namespace_ids`, `namespace_endpoints`, `iam_application_ids`, `iam_policy_ids`, `iam_api_key_access_keys`, all maps; `iam_api_key_secret_keys` (sensitive; only entries without `secret_id`, so empty when Secret Manager is used).

### Testing and CI

Unit suite with `mock_provider "scaleway"`: one rejected-input run per validation and per precondition (`expect_failures`), one `command = plan` run per check plus a silent one, output runs. Integration fixture `tests/integration/` like `scaleway-redis`/`scaleway-gen-ai`: modes `owner`, `least` (SKIPPED unless `*_LEAST` is set) and `complete` (IAM, which needs organization rights). Provider block only in `tests/integration/providers.tf` and `examples/<name>/providers.tf`.

### Phase C plan (real account, fr-par; cost under EUR 0.05, about 10 minutes)

1. `MODE=owner tests/integration/run.sh`: plan, apply of a private namespace plus (complete) pull and push identities with keys written to a fixture-created Secret Manager secret each; assertions with `scw registry namespace get` (private, endpoint, name, description) and `scw iam` (policy rule project and permission sets).
2. Smoke (P2: every podman call uses `--authfile $work/auth.json`, so nothing is written to `${XDG_RUNTIME_DIR}/containers/auth.json`; `podman logout` in cleanup; the auth file is deleted with `$work` and is searched with the real key as needle): no crane/skopeo/docker locally (`podman` is present). If `podman` can log in and push a tiny image (`podman login rg.fr-par.scw.cloud -u nologin --password-stdin` with the key from Secret Manager over stdin, never argv), do: pull key can pull, pull key cannot push, push key can push. Otherwise assert through the API only (`scw registry image list`, `scw iam policy get` permission sets) and say that the data path was not exercised. Anonymous pull of a private namespace must be refused (`curl` to the registry token endpoint without credentials, expecting 401/403).
3. Secret checks as described above, empty second plan, destroy. If namespaces with images fail to delete, `run.sh` deletes the images with `scw registry image delete` and retries, acting only on namespace ids taken from this run's state (`tofu state pull`/outputs), never on a name search; its outcome is reported. P2: the real key of each identity is read from Secret Manager into a 0600 file under `$work` and used as the needle (positive control first) over plan JSON, every unzipped plan member, state, outputs, logs and the auth file.
4. Leftover listing filtered on the run name (namespaces, IAM applications and policies, secrets), listing only.
5. Local state; credentials from `mise.local.toml` in the environment only.

## Risks / Trade-offs

- Replacement of a namespace deletes its images → name pinning, documentation, plan review; images are rebuildable artefacts by design.
- Project-wide permission sets: a pull key can read every namespace of the project → documented; use one project per trust boundary.
- IAM creation needs near-administrator rights → documented, separate stack; the module is useful without `iam_access`.
- Description limit (255) and delete-with-images behaviour were confirmed in Phase C.

## Phase C findings

On fr-par (provider 2.93.0, OpenTofu 1.13.10): the API accepts the deletion of a namespace holding an image and removes it asynchronously (status `deleting`, gone within seconds), so the image-emptying fallback of `run.sh` was not needed. Pull and push were exercised with `podman` (push key pushes, pull key pulls, pull key cannot push, anonymous pull of the private namespace refused with an authfile `{}`; an anonymous call to the registry API returns HTTP 401). The description limit was probed with create/delete calls: 255 accepted, 256 rejected, so the module validates <= 255.
