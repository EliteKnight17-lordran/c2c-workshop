# providers.tf — GIVEN (you don't need to change this file).
#
# This project sets up CI/CD once, from your laptop. Its own state stays on
# your laptop (cicd/terraform.tfstate, never committed), so the pipeline can
# never change or delete the role it logs in with.

terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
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

data "aws_caller_identity" "current" {}

locals {
  prefix     = "c2c-${var.your_name}"
  account_id = data.aws_caller_identity.current.account_id

  # Names of things the frontend and backend projects create. The deploy
  # role (main.tf) may manage only these.
  site_bucket  = "${local.prefix}-site-${local.account_id}"
  state_bucket = "${local.prefix}-tfstate-${local.account_id}"
}
