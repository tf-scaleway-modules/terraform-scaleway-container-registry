output "namespace_ids" {
  description = "Regional ID of each namespace."
  value       = module.container_registry.namespace_ids
}

output "namespace_endpoints" {
  description = "Registry endpoint of each namespace."
  value       = module.container_registry.namespace_endpoints
}

output "secret_ids" {
  description = "Secret Manager secrets of the API keys, keyed pull and push (empty without IAM)."
  value       = { for k, s in scaleway_secret.key : k => s.id }
}

output "iam_policy_ids" {
  description = "IAM policy of each identity."
  value       = module.container_registry.iam_policy_ids
}

output "iam_api_key_access_keys" {
  description = "Access key of each API key."
  value       = module.container_registry.iam_api_key_access_keys
}
