# Two private namespaces, a read-only (pull) and a full-access (push) identity
# whose API key secrets are written to Secret Manager secrets, never to state.
# Creating IAM objects needs organization-scoped IAM rights.

locals {
  tags = ["purpose=module-test"]
}

resource "scaleway_secret" "key" {
  for_each = toset(["pull", "push"])

  name       = "${var.name_prefix}-${each.key}-key"
  tags       = local.tags
  project_id = var.project_id
}

module "container_registry" {
  source = "../.."

  project_id = var.project_id
  tags       = local.tags

  namespaces = {
    app = {
      name        = var.name_prefix
      description = "Application images"
    }
    tools = {
      name        = "${var.name_prefix}-t"
      description = "Build tooling images"
    }
  }

  iam_access = {
    pull = {
      name = "${var.name_prefix}-pull"
      api_key = {
        description = "${var.name_prefix} pull key"
        secret_id   = scaleway_secret.key["pull"].id
        expires_at  = var.expires_at
      }
    }
    push = {
      name            = "${var.name_prefix}-push"
      permission_sets = ["ContainerRegistryFullAccess"]
      api_key = {
        description = "${var.name_prefix} push key"
        secret_id   = scaleway_secret.key["push"].id
        expires_at  = var.expires_at
      }
    }
  }
}
