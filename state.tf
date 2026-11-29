# state.tf — Lab 4: keep Terraform's state in S3 instead of on your laptop.
#
# The state file is like a netlist: Terraform's record of what it actually
# built. GitHub Actions needs the SAME record your laptop has, so in Lab 4
# we move it to a shared S3 bucket.
#
# Lab 4 steps:
#   1. cd bootstrap, then: terraform init and terraform apply
#      (it asks for your_name: type the same one as in ../terraform.tfvars)
#   2. Copy the "bucket" line from its backend_block output into the block below
#   3. Uncomment the block below (remove the "# " at the start of each line)
#   4. Back in the repo root: terraform init -migrate-state   (answer "yes")

# terraform {
#   backend "s3" {
#     bucket       = "c2c-YOURNAME-tfstate-123456789012" # from the bootstrap output
#     key          = "c2c/terraform.tfstate"
#     region       = "ap-southeast-1"
#     encrypt      = true
#     use_lockfile = true # a lock file in S3 stops two applies running at once
#   }
# }
