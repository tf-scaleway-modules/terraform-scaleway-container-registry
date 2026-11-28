output "namespace_endpoints" {
  description = "Registry endpoint of the namespace: push and pull `<endpoint>/<image>:<tag>`."
  value       = module.container_registry.namespace_endpoints
}
