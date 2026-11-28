# Unit tests: mock provider, command = plan (apply only for the output runs).
# No Scaleway account, no network beyond `tofu init`.

mock_provider "scaleway" {
  mock_resource "scaleway_registry_namespace" {
    defaults = {
      id       = "fr-par/33333333-3333-3333-3333-333333333333"
      endpoint = "rg.fr-par.scw.cloud/app"
    }
  }

  mock_resource "scaleway_iam_application" {
    defaults = {
      id = "44444444-4444-4444-4444-444444444444"
    }
  }

  mock_resource "scaleway_iam_api_key" {
    defaults = {
      access_key = "SCWXXXXXXXXXXXXXXXXX"
      secret_key = "00000000-0000-4000-8000-000000000000"
    }
  }
}

variables {
  project_id = "11111111-1111-1111-1111-111111111111"
}

run "no_input_creates_nothing" {
  command = plan

  assert {
    condition     = length(scaleway_registry_namespace.this) == 0 && length(scaleway_iam_application.this) == 0 && length(scaleway_iam_policy.this) == 0 && length(scaleway_iam_api_key.this) == 0
    error_message = "nothing is planned with default inputs"
  }
  assert {
    condition     = length(output.namespace_ids) == 0 && length(output.iam_application_ids) == 0
    error_message = "outputs are empty maps"
  }
}

run "private_namespace_defaults" {
  command = plan

  variables {
    namespaces = { app = { description = "app images" } }
  }

  assert {
    condition     = scaleway_registry_namespace.this["app"].name == "app" && scaleway_registry_namespace.this["app"].is_public == false && scaleway_registry_namespace.this["app"].description == "app images"
    error_message = "name from the key, private, description passed"
  }
  assert {
    condition     = scaleway_registry_namespace.this["app"].project_id == "11111111-1111-1111-1111-111111111111"
    error_message = "project passed through"
  }
}

run "explicit_name_and_region" {
  command = plan

  variables {
    region     = "nl-ams"
    namespaces = { app = { name = "team-app.v1_x" } }
  }

  assert {
    condition     = scaleway_registry_namespace.this["app"].name == "team-app.v1_x" && scaleway_registry_namespace.this["app"].region == "nl-ams"
    error_message = "pinned name and region passed"
  }
}

run "public_opt_in" {
  command = plan

  variables {
    allow_public_namespaces = true
    namespaces              = { site = { is_public = true } }
  }

  assert {
    condition     = scaleway_registry_namespace.this["site"].is_public == true
    error_message = "public namespace planned with the opt-in"
  }
  expect_failures = [check.public_namespaces]
}

run "pull_and_push_identities" {
  command = plan

  variables {
    tags = ["purpose=module-test"]
    iam_access = {
      pull = {}
      push = { permission_sets = ["ContainerRegistryFullAccess"], api_key = { secret_id = "fr-par/22222222-2222-2222-2222-222222222222", expires_at = "2030-01-01T00:00:00Z" } }
    }
  }

  assert {
    condition     = length(scaleway_iam_application.this) == 2 && length(scaleway_iam_policy.this) == 2 && length(scaleway_iam_api_key.this) == 1
    error_message = "two identities, one key"
  }
  assert {
    condition     = one(scaleway_iam_policy.this["pull"].rule).permission_set_names == toset(["ContainerRegistryReadOnly"]) && one(scaleway_iam_policy.this["push"].rule).permission_set_names == toset(["ContainerRegistryFullAccess"])
    error_message = "pull is read-only, push is full access"
  }
  assert {
    condition     = contains(one(scaleway_iam_policy.this["pull"].rule).project_ids, "11111111-1111-1111-1111-111111111111") && scaleway_iam_api_key.this["push"].default_project_id == "11111111-1111-1111-1111-111111111111"
    error_message = "policy and key are scoped to the project"
  }
  assert {
    condition     = scaleway_iam_api_key.this["push"].secret_id == "fr-par/22222222-2222-2222-2222-222222222222"
    error_message = "key secret goes to Secret Manager"
  }
  expect_failures = [check.full_access_permissions]
}

# ---- rejected inputs -------------------------------------------------------

run "reject_project_id" {
  command = plan
  variables {
    project_id = "my-project"
  }
  expect_failures = [var.project_id]
}

run "reject_region" {
  command = plan
  variables {
    region = "us-east"
  }
  expect_failures = [var.region]
}

run "reject_region_zone" {
  command = plan
  variables {
    region = "fr-par-1"
  }
  expect_failures = [var.region]
}

run "reject_tags" {
  command = plan
  variables {
    tags = ["production"]
  }
  expect_failures = [var.tags]
}

run "reject_namespace_name_uppercase" {
  command = plan
  variables {
    namespaces = { app = { name = "Bad_Name" } }
  }
  expect_failures = [var.namespaces]
}

run "reject_namespace_name_too_long" {
  command = plan
  variables {
    namespaces = { app = { name = join("", [for i in range(51) : "a"]) } }
  }
  expect_failures = [var.namespaces]
}

run "accept_namespace_name_50" {
  command = plan
  variables {
    namespaces = { app = { name = join("", [for i in range(50) : "a"]) } }
  }
}

run "reject_namespace_description" {
  command = plan
  variables {
    namespaces = { app = { description = join("", [for i in range(256) : "a"]) } }
  }
  expect_failures = [var.namespaces]
}

run "reject_public_without_opt_in" {
  command = plan
  variables {
    namespaces = { app = { is_public = true } }
  }
  expect_failures = [scaleway_registry_namespace.this["app"], check.public_namespaces]
}

run "reject_iam_name" {
  command = plan
  variables {
    iam_access = { pull = { name = "" } }
  }
  expect_failures = [var.iam_access]
}

run "reject_iam_permission_set" {
  command = plan
  variables {
    iam_access = { pull = { permission_sets = ["AllProductsFullAccess"] } }
  }
  expect_failures = [var.iam_access]
}

run "reject_iam_empty_permission_sets" {
  command = plan
  variables {
    iam_access = { pull = { permission_sets = [] } }
  }
  expect_failures = [var.iam_access]
}

run "reject_iam_without_project" {
  command = plan
  variables {
    project_id = null
    iam_access = { pull = {} }
  }
  expect_failures = [var.iam_access]
}

run "reject_expires_at" {
  command = plan
  variables {
    iam_access = { pull = { api_key = { expires_at = "next year", secret_id = "fr-par/22222222-2222-2222-2222-222222222222" } } }
  }
  expect_failures = [var.iam_access]
}

run "reject_secret_id" {
  command = plan
  variables {
    iam_access = { pull = { api_key = { secret_id = "my-secret" } } }
  }
  expect_failures = [var.iam_access]
}

run "reject_key_without_secret_or_opt_in" {
  command = plan
  variables {
    iam_access = { pull = { api_key = {} } }
  }
  expect_failures = [var.iam_access]
}

run "key_in_state_opt_in" {
  command = apply
  variables {
    iam_access = { pull = { api_key = { allow_secret_in_state = true, expires_at = "2030-01-01T00:00:00Z" } } }
  }
  assert {
    condition     = length(scaleway_iam_api_key.this) == 1 && length(nonsensitive(keys(output.iam_api_key_secret_keys))) == 1
    error_message = "opt-in key is planned and its secret is in the sensitive output"
  }
}

# ---- checks ----------------------------------------------------------------

run "check_public_namespaces" {
  command = plan
  variables {
    allow_public_namespaces = true
    namespaces              = { site = { is_public = true } }
  }
  expect_failures = [check.public_namespaces]
}

run "check_api_key_expiry" {
  command = plan
  variables {
    iam_access = { pull = { api_key = { secret_id = "fr-par/22222222-2222-2222-2222-222222222222" } } }
  }
  expect_failures = [check.api_key_expiry]
}

run "check_full_access" {
  command = plan
  variables {
    iam_access = { push = { permission_sets = ["ContainerRegistryFullAccess"] } }
  }
  expect_failures = [check.full_access_permissions]
}

run "checks_silent_when_clean" {
  command = plan
  variables {
    namespaces = { app = {} }
    iam_access = { pull = { api_key = { secret_id = "fr-par/22222222-2222-2222-2222-222222222222", expires_at = "2030-01-01T00:00:00Z" } } }
  }
  assert {
    condition     = length(scaleway_iam_api_key.this) == 1
    error_message = "clean configuration plans and raises no check warning (a warning would fail the run)"
  }
}

# ---- outputs ---------------------------------------------------------------

run "outputs" {
  command = apply
  variables {
    namespaces = { app = {} }
    iam_access = { pull = { api_key = { secret_id = "fr-par/22222222-2222-2222-2222-222222222222", expires_at = "2030-01-01T00:00:00Z" } } }
  }
  assert {
    condition     = output.namespace_ids["app"] == "fr-par/33333333-3333-3333-3333-333333333333" && output.namespace_endpoints["app"] == "rg.fr-par.scw.cloud/app"
    error_message = "namespace outputs keyed like the input"
  }
  assert {
    condition     = output.iam_api_key_access_keys["pull"] == "SCWXXXXXXXXXXXXXXXXX" && length(nonsensitive(output.iam_api_key_secret_keys)) == 0
    error_message = "access key exposed; no secret key output when Secret Manager is used"
  }
}

run "accept_namespace_description_255" {
  command = plan
  variables {
    namespaces = { app = { description = join("", [for i in range(255) : "a"]) } }
  }
}
