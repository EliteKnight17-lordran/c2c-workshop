# variables.tf — the "knobs" of this project.
#
# Variables are like parameters (generics) in Verilog/VHDL: same design,
# different value per student. Set your own values in terraform.tfvars.

variable "your_name" {
  description = "Your short name. Used in every resource name, e.g. student07."
  type        = string

  # AWS names have strict rules (S3 buckets especially), so we check early
  # instead of failing halfway through an apply.
  validation {
    condition     = can(regex("^[a-z0-9-]{3,20}$", var.your_name))
    error_message = "your_name must be 3-20 characters: lowercase letters, digits and hyphens only (e.g. student07)."
  }
}

variable "region" {
  description = "AWS region to build in. Sydney: the region the workshop account allows. On your own account, Singapore (ap-southeast-1) is closest to the Philippines."
  type        = string
  default     = "ap-southeast-2"
}

variable "github_repo" {
  description = "Lab 4: your GitHub repo as \"owner/repo\". Leave empty until Lab 4."
  type        = string
  default     = ""

  validation {
    condition     = var.github_repo == "" || can(regex("^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$", var.github_repo))
    error_message = "github_repo must look like \"owner/repo\", e.g. \"juandelacruz/c2c-workshop\" (no https://, no .git)."
  }
}

variable "create_github_oidc_provider" {
  description = "Lab 4: an AWS account can have only ONE GitHub OIDC provider. Set to false if someone else in a shared account already created it."
  type        = bool
  default     = true
}
