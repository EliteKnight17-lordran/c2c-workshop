# bootstrap/main.tf — Lab 4: create the S3 bucket that will hold Terraform state.
#
# Chicken-and-egg: the main project wants its state in S3, but something has
# to create that bucket first. This tiny separate project does it, and keeps
# its own (small) state on your laptop.
#
# Run from this folder:
#   terraform init
#   terraform apply        (type the same your_name as in ../terraform.tfvars)

terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

variable "your_name" {
  description = "Same value as your_name in ../terraform.tfvars, e.g. student07."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]{3,20}$", var.your_name))
    error_message = "your_name must be 3-20 characters: lowercase letters, digits and hyphens only (e.g. student07)."
  }
}

variable "region" {
  description = "Must match the region of the main project."
  type        = string
  default     = "ap-southeast-2"
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "from-circuits-to-cloud"
      Owner     = var.your_name
      ManagedBy = "terraform"
    }
  }
}

data "aws_caller_identity" "current" {}

# The state bucket. ../cicd.tf builds the same name to give GitHub Actions access.
resource "aws_s3_bucket" "state" {
  bucket = "c2c-${var.your_name}-tfstate-${data.aws_caller_identity.current.account_id}"

  # Lets cleanup delete the bucket with its files and old versions inside.
  # In real work, keep state buckets protected (force_destroy = false).
  force_destroy = true
}

# Versioning keeps every old copy of the state: an "undo" if a state file
# ever gets corrupted.
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

# State files can contain sensitive values, so nothing here is ever public.
resource "aws_s3_bucket_public_access_block" "state" {
  bucket = aws_s3_bucket.state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

output "state_bucket" {
  value = aws_s3_bucket.state.bucket
}

# Copy-paste this into ../state.tf (Lab 4).
output "backend_block" {
  value = <<-EOT
    terraform {
      backend "s3" {
        bucket       = "${aws_s3_bucket.state.bucket}"
        key          = "c2c/terraform.tfstate"
        region       = "${var.region}"
        encrypt      = true
        use_lockfile = true
      }
    }
  EOT
}
