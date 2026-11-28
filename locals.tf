# ╔══════════════════════════════════════════════════════════════════════════════╗
# ║                              LOCAL VALUES                                    ║
# ║                                                                              ║
# ║  Entries of iam_access that create an API key.                               ║
# ╚══════════════════════════════════════════════════════════════════════════════╝

locals {
  iam_api_keys = { for k, a in var.iam_access : k => a.api_key if a.api_key != null }
}
