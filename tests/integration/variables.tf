variable "project_id" {
  description = "Sandbox project."
  type        = string
}

variable "name" {
  description = "Run name `tfmod-container-registry-it-<suffix>`; every resource name starts with it."
  type        = string
}

variable "expires_at" {
  description = "Expiry of the IAM API keys (UTC)."
  type        = string
}

variable "iam" {
  description = "Creates the IAM applications, policies and API keys (needs organization-scoped IAM rights: owner mode only)."
  type        = bool
  default     = true
}
