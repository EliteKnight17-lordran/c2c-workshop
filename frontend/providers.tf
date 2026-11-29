# providers.tf — GIVEN (you don't need to change this file).
#
# Tells Terraform which "provider" to use and where to build. A provider is
# like the vendor toolchain for an FPGA: it turns your description into real
# hardware. The AWS provider turns your .tf files into AWS API calls.

terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0" # any 6.x release
    }
  }
}

provider "aws" {
  region = var.region

  # Stamped on everything we create, so you can always find (and clean up)
  # your lab resources.
  default_tags {
    tags = {
      Project   = "from-circuits-to-cloud"
      Owner     = var.your_name
      ManagedBy = "terraform"
    }
  }
}

# Who am I logged in as? We use the 12-digit account ID to make the bucket
# name unique across the whole world.
data "aws_caller_identity" "current" {}

locals {
  # Every name starts with this, so 40 students can share one AWS account.
  prefix     = "c2c-${var.your_name}"
  account_id = data.aws_caller_identity.current.account_id
}
