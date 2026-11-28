# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                              INPUT VARIABLES                                 ║
# ║                                                                              ║
# ║  Project, namespaces and the optional IAM access.                            ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

# ==============================================================================
# Project and region
# ==============================================================================

variable "project_id" {
  description = "Scaleway Project ID (UUID) in which the namespaces are created. `null` uses the default project of the provider configuration. Required when `iam_access` is set: its policies are scoped to this project."
  type        = string
  default     = null

  validation {
    condition     = var.project_id == null || can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.project_id))
    error_message = "Project ID must be a valid UUID."
  }
}

variable "region" {
  description = "Scaleway region of the namespaces: `fr-par`, `nl-ams` or `pl-waw`. `null` uses the region of the provider configuration. Changing it replaces every namespace and deletes its images."
  type        = string
  default     = null

  validation {
    condition     = var.region == null || contains(["fr-par", "nl-ams", "pl-waw"], coalesce(var.region, "none"))
    error_message = "Region must be one of fr-par, nl-ams, pl-waw."
  }
}

variable "tags" {
  description = "Tags added to the IAM applications and policies, as `key=value` strings (the namespace resource has no tags)."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for t in var.tags : can(regex("^[^=\\s]+=\\S*$", t))])
    error_message = "Tags must be key=value strings."
  }
}

# ==============================================================================
# Namespaces
# ==============================================================================

variable "namespaces" {
  description = <<-EOT
    Map of Container Registry namespaces, keyed by a stable reference used by the outputs. `name` defaults to the key. Namespaces are private unless `is_public = true`, which also needs `allow_public_namespaces = true`.
    DESTRUCTIVE EDITS: a change of `name` or `region` replaces the namespace and DELETES ITS IMAGES; so does renaming the map key, even when `name` is pinned (the resource address changes). To rename a key safely, add in the calling module `moved { from = module.<name>.scaleway_registry_namespace.this["old"], to = module.<name>.scaleway_registry_namespace.this["new"] }` (one argument per line in HCL).
  EOT
  type = map(object({
    name        = optional(string)
    description = optional(string, "")
    is_public   = optional(bool, false)
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, n in var.namespaces :
      can(regex("^[a-z0-9]+([._-][a-z0-9]+)*$", (n.name != null ? n.name : k))) && length((n.name != null ? n.name : k)) <= 50
    ])
    error_message = "Namespace names must be 1-50 lowercase letters or digits, optionally separated by single periods, dashes or underscores."
  }

  validation {
    condition     = alltrue([for n in var.namespaces : length(n.description) <= 255])
    error_message = "Namespace descriptions must be at most 255 characters."
  }
}

variable "allow_public_namespaces" {
  description = "Allows `namespaces[*].is_public = true`: anyone can then pull the images of that namespace without credentials. Keep `false` unless the images are meant to be published."
  type        = bool
  default     = false
}

# ==============================================================================
# IAM access
# ==============================================================================

variable "iam_access" {
  description = <<-EOT
    Optional identities to pull from or push to the registry, keyed by a stable reference (for example `pull`, `push`). Each entry creates an IAM application and a policy scoped to `project_id` (required) with `permission_sets` (`ContainerRegistryReadOnly` by default, to pull; `ContainerRegistryFullAccess`, to push, also lets the key overwrite and delete images, delete namespaces and make them public). The permission is project-wide: it cannot be limited to one namespace. `name` defaults to the key. With `api_key`, the key secret is written to the Secret Manager secret `secret_id`, so it stays out of the state; without `secret_id` it lands in the state and needs `allow_secret_in_state = true`.
    KEY ROTATION: `expires_at` and `secret_id` are ForceNew, so changing either replaces the key and writes a NEW VERSION of the same secret; the old version stays enabled until you disable it, and consumers must read `latest`.
    Creating IAM objects needs organization-scoped IAM rights: apply it from a separate, gated stack. `{}` creates nothing.
  EOT
  type = map(object({
    name            = optional(string)
    description     = optional(string, "Pulls from or pushes to the Container Registry of the project")
    permission_sets = optional(list(string), ["ContainerRegistryReadOnly"])
    api_key = optional(object({
      description           = optional(string, "Container Registry access")
      expires_at            = optional(string)
      secret_id             = optional(string)
      allow_secret_in_state = optional(bool, false)
    }))
  }))
  default = {}

  validation {
    condition     = alltrue([for k, a in var.iam_access : length((a.name != null ? a.name : k)) >= 1 && length((a.name != null ? a.name : k)) <= 64])
    error_message = "iam_access names must be 1-64 characters."
  }

  validation {
    condition = alltrue([
      for a in var.iam_access :
      length(a.permission_sets) > 0 && alltrue([for p in a.permission_sets : contains(["ContainerRegistryReadOnly", "ContainerRegistryFullAccess"], p)])
    ])
    error_message = "permission_sets must be a non-empty list of ContainerRegistryReadOnly or ContainerRegistryFullAccess."
  }

  validation {
    condition     = length(var.iam_access) == 0 || var.project_id != null
    error_message = "iam_access requires project_id: the policy is scoped to one project."
  }

  validation {
    condition     = alltrue([for a in var.iam_access : try(a.api_key.expires_at, null) == null || can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$", a.api_key.expires_at))])
    error_message = "expires_at must be a UTC timestamp YYYY-MM-DDTHH:MM:SSZ."
  }

  validation {
    condition     = alltrue([for a in var.iam_access : try(a.api_key.secret_id, null) == null || can(regex("^([a-z]{2}-[a-z]{3}/)?[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", a.api_key.secret_id))])
    error_message = "secret_id must be a UUID or <region>/<uuid>."
  }

  validation {
    condition     = alltrue([for a in var.iam_access : a.api_key == null || a.api_key.secret_id != null || a.api_key.allow_secret_in_state])
    error_message = "An API key without secret_id stores its secret in state: set allow_secret_in_state = true to accept it, or give a Secret Manager secret_id."
  }
}
