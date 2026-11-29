# providers.tf — GIVEN (you don't need to change this file).
#
# Same as frontend/providers.tf, plus the "archive" provider, which zips
# lambda/app.py so AWS Lambda can run it.

terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
  }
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

locals {
  # Every name starts with this, so 40 students can share one AWS account.
  prefix = "c2c-${var.your_name}"
}
