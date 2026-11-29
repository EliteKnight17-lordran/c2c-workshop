# variables.tf — GIVEN. The "knobs" of this project; set them in terraform.tfvars.
#
# Variables are like parameters (generics) in Verilog/VHDL: same design,
# different value per student.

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
