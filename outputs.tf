# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                              OUTPUTS                                         ║
# ║                                                                              ║
# ║  Namespaces and IAM identities, keyed like their input maps.                 ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

output "namespace_ids" {
  description = "Regional ID (`<region>/<uuid>`) of each namespace, keyed like `namespaces`."
  value       = { for k, n in scaleway_registry_namespace.this : k => n.id }
}

output "namespace_endpoints" {
  description = "Registry endpoint of each namespace (`rg.<region>.scw.cloud/<name>`), the prefix of the image names to push and pull, keyed like `namespaces`."
  value       = { for k, n in scaleway_registry_namespace.this : k => n.endpoint }
}

output "iam_application_ids" {
  description = "ID of the IAM application of each `iam_access` entry."
  value       = { for k, a in scaleway_iam_application.this : k => a.id }
}

output "iam_policy_ids" {
  description = "ID of the IAM policy of each `iam_access` entry."
  value       = { for k, p in scaleway_iam_policy.this : k => p.id }
}

output "iam_api_key_access_keys" {
  description = "Access key of each IAM API key, keyed like `iam_access`. The secret keys are in the Secret Manager secrets `iam_access[*].api_key.secret_id`."
  value       = { for k, a in scaleway_iam_api_key.this : k => a.access_key }
}

output "iam_api_key_secret_keys" {
  description = "Secret key of the IAM API keys created without `secret_id` (`allow_secret_in_state`); keys written to Secret Manager are absent."
  value       = { for k, a in scaleway_iam_api_key.this : k => a.secret_key if local.iam_api_keys[k].secret_id == null }
  sensitive   = true
}
