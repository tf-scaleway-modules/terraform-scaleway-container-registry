# Fixture: one private namespace and, with iam, a pull and a push identity whose
# keys go to Secret Manager secrets created here. run.sh applies it, asserts
# server-side, requires an empty second plan and destroys.

locals {
  tags = ["purpose=module-test"]
}

resource "scaleway_secret" "key" {
  for_each = var.iam ? toset(["pull", "push"]) : toset([])

  name       = "${var.name}-${each.key}-key"
  tags       = local.tags
  project_id = var.project_id
}

module "container_registry" {
  source = "../.."

  project_id = var.project_id
  tags       = local.tags

  namespaces = {
    app = {
      name        = var.name
      description = "tfmod integration test"
    }
  }

  iam_access = {
    for k, secret in scaleway_secret.key : k => {
      name            = "${var.name}-${k}"
      permission_sets = [k == "push" ? "ContainerRegistryFullAccess" : "ContainerRegistryReadOnly"]
      api_key = {
        description = "${var.name} ${k} key"
        secret_id   = secret.id
        expires_at  = var.expires_at
      }
    }
  }
}
