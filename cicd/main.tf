# main.tf — Lab 4: everything GitHub Actions needs, made once from your laptop.

# Block 1: a bucket for Terraform's state files (frontend and backend).
# The state file is like a netlist: Terraform's record of what it built.
# GitHub Actions needs the SAME record your laptop has, so it lives here.
resource "aws_s3_bucket" "state" {
  bucket        = local.state_bucket
  force_destroy = true # lets cleanup delete it with the files inside
}

# Versioning keeps every old copy of the state: an "undo" button.
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

# State can hold sensitive values, so this bucket is never public.
resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Block 2: GitHub's "ID card checker" (OIDC provider). AWS uses it to verify
# that a login really comes from GitHub. Only one per AWS account: in the
# workshop account it already exists, so we just look it up.
resource "aws_iam_openid_connect_provider" "github" {
  count          = var.create_github_oidc_provider ? 1 : 0
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_openid_connect_provider" "github" {
  count = var.create_github_oidc_provider ? 0 : 1
  url   = "https://token.actions.githubusercontent.com"
}

locals {
  github_oidc_arn = one(concat(
    aws_iam_openid_connect_provider.github[*].arn,
    data.aws_iam_openid_connect_provider.github[*].arn,
  ))
}

# Block 3: the deploy role: what GitHub Actions becomes inside AWS.
# Only workflow runs from YOUR repo (any branch or pull request) may use it.
# No access keys are stored anywhere.
resource "aws_iam_role" "deploy" {
  name = "${local.prefix}-deploy"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = local.github_oidc_arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = { "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com" }
        # GitHub writes the repo in one of two ways, so we accept both:
        #   repo:owner/repo:...   or   repo:owner@12345/repo@67890:...
        StringLike = { "token.actions.githubusercontent.com:sub" = [
          "repo:${var.github_repo}:*",
          "repo:${replace(var.github_repo, "/", "@*/")}@*:*",
        ] }
      }
    }]
  })
}

# Block 4: what the deploy role may DO: only this lab's resources, only
# those named c2c-<your_name>-... wherever AWS allows naming them.
resource "aws_iam_role_policy" "deploy" {
  name = "${local.prefix}-deploy"
  role = aws_iam_role.deploy.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { # Terraform state: read and write the state files and their lock files
        Effect   = "Allow"
        Action   = ["s3:ListBucket", "s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = ["arn:aws:s3:::${local.state_bucket}", "arn:aws:s3:::${local.state_bucket}/*"]
      },
      { # Frontend: the website bucket and its files (aws s3 sync)
        Effect   = "Allow"
        Action   = "s3:*"
        Resource = ["arn:aws:s3:::${local.site_bucket}", "arn:aws:s3:::${local.site_bucket}/*"]
      },
      { # Backend: the table, the function and its logs
        Effect = "Allow"
        Action = ["dynamodb:*", "lambda:*", "logs:*"]
        Resource = [
          "arn:aws:dynamodb:${var.region}:${local.account_id}:table/${local.prefix}-*",
          "arn:aws:lambda:${var.region}:${local.account_id}:function:${local.prefix}-*",
          "arn:aws:logs:${var.region}:${local.account_id}:log-group:/aws/lambda/${local.prefix}-*",
        ]
      },
      { # Backend: HTTP APIs get random IDs, so they can't be scoped by name
        Effect   = "Allow"
        Action   = "apigateway:*"
        Resource = ["arn:aws:apigateway:${var.region}::/apis", "arn:aws:apigateway:${var.region}::/apis/*", "arn:aws:apigateway:${var.region}::/tags/*"]
      },
      { # Backend: manage the Lambda's role (only that one) and hand it to Lambda
        Effect = "Allow"
        Action = [
          "iam:GetRole", "iam:CreateRole", "iam:DeleteRole", "iam:UpdateAssumeRolePolicy",
          "iam:TagRole", "iam:UntagRole", "iam:ListRolePolicies", "iam:ListAttachedRolePolicies",
          "iam:GetRolePolicy", "iam:PutRolePolicy", "iam:DeleteRolePolicy",
          "iam:ListInstanceProfilesForRole", "iam:PassRole",
        ]
        Resource = "arn:aws:iam::${local.account_id}:role/${local.prefix}-lambda"
      },
      { # Terraform lists log groups when it checks; AWS can't scope this one
        Effect   = "Allow"
        Action   = "logs:DescribeLogGroups"
        Resource = "*"
      },
    ]
  })
}
