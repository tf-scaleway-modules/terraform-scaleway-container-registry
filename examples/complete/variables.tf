variable "project_id" {
  description = "Project of the namespaces and of the IAM policies (UUID)."
  type        = string
}

variable "name_prefix" {
  description = "Prefix of every resource name."
  type        = string
  default     = "tfmod-container-registry-it"
}

variable "expires_at" {
  description = "Expiry of the IAM API keys (UTC, YYYY-MM-DDTHH:MM:SSZ)."
  type        = string
}
