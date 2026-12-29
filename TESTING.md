# Testing

Two suites: unit tests that never contact Scaleway, and an integration fixture that applies the module to a real account. Run the cheap checks first.

## Format, lint, validate, scan

```sh
tofu fmt -check -recursive
tflint --init && tflint --recursive
tofu init -backend=false && tofu validate
for d in examples/*/ tests/integration/; do (cd "$d" && tofu init -backend=false && tofu validate); done
mise run scan     # trivy config and trivy fs, as the Trivy CI job
```

`pre-commit run -a` runs the formatting and lint hooks and regenerates the terraform-docs block of the README.

## Unit tests

```sh
mise run test     # tofu test
```

`tests/main.tftest.hcl` uses `mock_provider "scaleway"`: no account, key or network beyond `tofu init`. It covers the defaults, private and public namespaces, the IAM identities and keys, one rejected-input run per validation and precondition, one run per `check` (`command = plan`, `expect_failures = [check.<name>]`) plus a clean configuration, and the outputs. CI runs it in the `validate-opentofu` job (GitHub Actions).

## Integration tests

`tests/integration/` applies the module to a real account (region `fr-par`). `mise run test-integration` and the `integration` GitHub workflow run `tests/integration/run.sh`:

| Mode | Keys | What it proves |
|------|------|----------------|
| `owner` | `SCW_ACCESS_KEY`, `SCW_SECRET_KEY` (IAM rights needed) | A private namespace (name, description, endpoint, visibility checked with `scw registry namespace get`); anonymous registry API call refused; pull and push identities with project-scoped policies and keys in fixture-created Secret Manager secrets (`scw iam` assertions, real key secrets absent from plan, state, outputs and logs incl. the destroy log); empty second plan; destroy; no leftover |
| `least` | `SCW_ACCESS_KEY_LEAST`, `SCW_SECRET_KEY_LEAST`; prints `SKIPPED` when unset | The namespace flow without IAM (no IAM rights needed) with the least-privilege keys of `SECURITY.md` |
| `complete` | owner keys with IAM rights | `examples/complete` (two namespaces, the same IAM and secret checks as `owner`) plus the pull and push smoke test with podman and the destroy with an image inside |

Every name carries `tfmod-container-registry-it-<suffix>` (the GitHub run ID or the epoch, then the mode). The run destroys on exit, also on failure or interruption (`EXIT`, `INT`, `TERM`); the leftover check only lists and fails closed: a failing listing (`scw` error, unparsable answer, unusable podman) prints "listing failed, leftovers unknown" and fails the run at once, it never counts as clean. If a destroy fails, the images of the namespaces of THIS run's state (ids from the state file only, never a name search) are deleted with `scw registry image delete` and the destroy is retried. Observed on fr-par (provider 2.93.0): the API accepts deleting a namespace that holds an image, and removes it asynchronously (status `deleting`), so the leftover check lists again for up to 2 minutes before failing (it was gone on the first retry); the emptying fallback was therefore not needed and is not exercised by a real run.

### Smoke test and known limitations

No `crane`, `skopeo` or `docker` is required: the smoke test (complete mode) uses `podman` when it works (key over stdin, never in argv; every call has `--authfile $work/auth.json`, so `${XDG_RUNTIME_DIR}/containers/auth.json` is never written; logout and removal of the local images in cleanup). It checks: push with the push key, anonymous pull refused, pull with the pull key, push with the pull key refused, the image listed by the API; otherwise only API assertions run and the data path (pull and push) is reported as not exercised. A public namespace is not exercised by the integration run (unit tests cover it). `scaleway_registry_namespace` has no tags, so the tag `purpose=module-test` only applies to IAM objects.

### Cost and duration

Namespaces and IAM objects are free; a tiny test image and two Secret Manager secrets cost fractions of a cent. One run takes a few minutes.

### Running in CI and locally

The workflow `.github/workflows/integration.yml` needs `SCW_ACCESS_KEY`, `SCW_SECRET_KEY` and `SCW_DEFAULT_PROJECT_ID` (optionally the `*_LEAST` pair) as **secrets of the GitHub environment `scaleway-sandbox`**, created by a maintainer. The environment is restricted to the `main` branch and `v*` tags, so a pull request or any other ref never receives the keys, and only the integration job declares it. The workflow never runs on pull requests and, without the secrets, shows the test job as skipped, with a `SKIPPED` warning. It runs `owner` and `least` (the `owner` key needs IAM rights) on release tags, on pushes to `main` that change `*.tf` or `tests/**`, weekly and on manual dispatch, one run at a time (`concurrency: scaleway-sandbox`), with `tofu` and `scw` downloaded and checksum-verified. `complete` (needs `podman`) is run locally with `mise run test-examples`. Locally, pass the keys for the command only, from your secret store or `mise.local.toml` (gitignored):

```sh
SCW_DEFAULT_PROJECT_ID=<project id> SCW_ACCESS_KEY=<key> SCW_SECRET_KEY=<secret> mise run test-integration
```

`MODE=owner tests/integration/run.sh` runs one mode.

### Plan files

Plan files are secrets (the provider may keep write-only values in provider-private data): `run.sh` unpacks and searches every member and never persists or uploads one.

The key secret search uses the REAL secrets read from Secret Manager into 0600 files under `$work` as needles (`grep -F -f`, never argv), after positive controls, over the state (a copy of the local state file: `tofu state pull` takes no `-state` flag), a fresh plan (JSON and every member of the unzipped plan file), the outputs and every captured log; the podman auth file is checked with the base64 `nologin:<key>` needle before and after logout.
