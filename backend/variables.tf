# variables.tf — GIVEN. The "knobs" of this project; set them in terraform.tfvars.

variable "your_name" {
  description = "The name on your login card, e.g. student07."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]{3,20}$", var.your_name))
    error_message = "your_name must be 3-20 characters: lowercase letters, digits and hyphens only (e.g. student07)."
  }
}

variable "region" {
  description = "AWS region to build in. The workshop account allows Sydney only."
  type        = string
  default     = "ap-southeast-2"
}

variable "site_url" {
  description = "Lab 3: your website's address, from the frontend's site_url output. The API will only trust this site."
  type        = string
  default     = ""

  validation {
    condition     = var.site_url == "" || can(regex("^https?://[^/]+$", var.site_url))
    error_message = "site_url must look like http://c2c-student07-site-123456789012.s3-website-ap-southeast-2.amazonaws.com (no / at the end)."
  }
}
