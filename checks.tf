# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                              PLAN-TIME CHECKS                                ║
# ║                                                                              ║
# ║  Warnings for legal but risky configurations. They never block the plan.     ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

check "public_namespaces" {
  assert {
    condition     = !anytrue([for n in var.namespaces : n.is_public])
    error_message = "A namespace is public: any client can pull its images without credentials."
  }
}

check "api_key_expiry" {
  assert {
    condition     = alltrue([for k in values(local.iam_api_keys) : k.expires_at != null])
    error_message = "An API key never expires: set expires_at and rotate it."
  }
}

check "full_access_permissions" {
  assert {
    condition     = !anytrue([for a in values(var.iam_access) : contains(a.permission_sets, "ContainerRegistryFullAccess")])
    error_message = "ContainerRegistryFullAccess lets the key push, overwrite and delete images, delete namespaces and make a namespace public: use it only for CI that publishes, and ContainerRegistryReadOnly to pull."
  }
}
