# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                              MAIN RESOURCES                                  ║
# ║                                                                              ║
# ║  Namespaces and the optional IAM access.                                     ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

# ==============================================================================
# Namespaces
# ==============================================================================

# name is ForceNew: a rename, a region change or a renamed map key replaces the
# namespace and deletes its images (see the namespaces variable).
resource "scaleway_registry_namespace" "this" {
  for_each = var.namespaces

  name        = each.value.name != null ? each.value.name : each.key
  description = each.value.description
  is_public   = each.value.is_public
  region      = var.region
  project_id  = var.project_id

  lifecycle {
    precondition {
      condition     = !each.value.is_public || var.allow_public_namespaces
      error_message = "Namespace ${each.key} is public: any client can pull its images without credentials. Set allow_public_namespaces = true to accept it."
    }
  }
}

# ==============================================================================
# IAM access (optional)
# ==============================================================================

resource "scaleway_iam_application" "this" {
  for_each = var.iam_access

  name        = each.value.name != null ? each.value.name : each.key
  description = each.value.description
  tags        = var.tags
}

resource "scaleway_iam_policy" "this" {
  for_each = var.iam_access

  name           = each.value.name != null ? each.value.name : each.key
  description    = each.value.description
  tags           = var.tags
  application_id = scaleway_iam_application.this[each.key].id

  # One project, never the organization. The permission is project-wide.
  rule {
    project_ids          = [var.project_id]
    permission_set_names = each.value.permission_sets
  }
}

resource "scaleway_iam_api_key" "this" {
  for_each = local.iam_api_keys

  application_id = scaleway_iam_application.this[each.key].id
  description    = each.value.description
  expires_at     = each.value.expires_at

  default_project_id = var.project_id

  # With secret_id the provider writes the secret key to Secret Manager and does
  # not store it in state (provider source v2.93.0, iam/api_key.go).
  # DEVIATION(terraform-security): without secret_id, secret_key lands in state
  # (sensitive); iam_api_key has no write-only argument. Opt-in through
  # iam_access[*].api_key.allow_secret_in_state.
  # expires_at and secret_id are ForceNew: a rotation replaces the key and adds a
  # new secret version; the old version stays enabled.
  secret_id = each.value.secret_id
}
