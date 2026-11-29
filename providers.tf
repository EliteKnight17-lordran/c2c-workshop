# providers.tf — which tools Terraform needs, and where to build things.
#
# A "provider" is like the vendor toolchain for an FPGA: it turns your
# description into real hardware. Here, the AWS provider turns our .tf files
# into AWS API calls.

terraform {
  # 1.10 or newer is needed for S3 state locking without DynamoDB (Lab 4).
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0" # any 6.x release, never 7.x (which may break things)
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7" # zips lambda/app.py for us (Lab 2)
    }
  }
}

provider "aws" {
  region = var.region

  # These tags are stamped on every resource we create, so you can always
  # find (and clean up) your lab resources in the AWS console.
  default_tags {
    tags = {
      Project   = "from-circuits-to-cloud"
      Owner     = var.your_name
      ManagedBy = "terraform"
    }
  }
}

# Who am I logged in as? We use the 12-digit account ID to make S3 bucket
# names unique across the whole world.
data "aws_caller_identity" "current" {}

locals {
  # Every resource name starts with this, so many students can share one
  # AWS account without their names colliding.
  prefix     = "c2c-${var.your_name}"
  account_id = data.aws_caller_identity.current.account_id
}
