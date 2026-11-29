# cicd.tf — Lab 4: let GitHub Actions deploy to AWS WITHOUT stored keys.
#
# OIDC in one sentence: GitHub gives each workflow run a signed "ID card",
# AWS checks the signature and the repo name on it, then hands out a
# temporary key that expires in an hour. Nothing secret is saved in GitHub.
#
# Everything here is skipped (count = 0) until you set github_repo in
# terraform.tfvars.

locals {
  cicd_enabled = var.github_repo != ""

  # Must match the bucket name made in bootstrap/main.tf.
  state_bucket = "${local.prefix}-tfstate-${local.account_id}"
}

# ---------------------------------------------------------------------------
# 1. The GitHub OIDC provider: tells AWS to trust GitHub's ID cards.
#    Only ONE can exist per AWS account. In a shared account, the first
#    student creates it; everyone else sets create_github_oidc_provider = false
#    and we just look it up.
# ---------------------------------------------------------------------------
resource "aws_iam_openid_connect_provider" "github" {
  count = local.cicd_enabled && var.create_github_oidc_provider ? 1 : 0

  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_openid_connect_provider" "github" {
  count = local.cicd_enabled && !var.create_github_oidc_provider ? 1 : 0

  url = "https://token.actions.githubusercontent.com"
}

locals {
  # Whichever of the two above exists.
  github_oidc_arn = one(concat(
    aws_iam_openid_connect_provider.github[*].arn,
    data.aws_iam_openid_connect_provider.github[*].arn,
  ))
}

# ---------------------------------------------------------------------------
# 2. The deploy role: what GitHub Actions becomes inside AWS.
#    Trust policy: ONLY workflow runs from YOUR repo can use it.
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "deploy_trust" {
  count = local.cicd_enabled ? 1 : 0

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_arn]
    }

    # The ID card must be meant for AWS...
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # ...and come from your repo (any branch or pull request).
    # Exact match, capital letters included. GitHub writes the repo in one of
    # two ways, so we accept both:
    #   older:  repo:owner/repo:...
    #   newer:  repo:owner@12345/repo@67890:...  (account and repo ID numbers)
    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "repo:${var.github_repo}:*",
        "repo:${replace(var.github_repo, "/", "@*/")}@*:*",
      ]
    }
  }
}

resource "aws_iam_role" "deploy" {
  count = local.cicd_enabled ? 1 : 0

  name               = "${local.prefix}-deploy"
  assume_role_policy = data.aws_iam_policy_document.deploy_trust[0].json
}

# ---------------------------------------------------------------------------
# 3. What the deploy role may do: only the services in this lab, and only
#    resources whose names start with c2c-<your_name> wherever AWS lets us
#    say so. Real teams scope this even tighter.
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "deploy_permissions" {
  count = local.cicd_enabled ? 1 : 0

  # Terraform state (Lab 4 bucket): read and write the state + lock file.
  statement {
    sid       = "TerraformState"
    actions   = ["s3:ListBucket", "s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["arn:aws:s3:::${local.state_bucket}", "arn:aws:s3:::${local.state_bucket}/*"]
  }

  # Website bucket: manage it and upload the React build (aws s3 sync).
  statement {
    sid       = "SiteBucket"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.site.arn, "${aws_s3_bucket.site.arn}/*"]
  }

  statement {
    sid       = "CounterTable"
    actions   = ["dynamodb:*"]
    resources = ["arn:aws:dynamodb:${var.region}:${local.account_id}:table/${local.prefix}-*"]
  }

  statement {
    sid       = "CounterFunction"
    actions   = ["lambda:*"]
    resources = ["arn:aws:lambda:${var.region}:${local.account_id}:function:${local.prefix}-*"]
  }

  # HTTP API IDs are random too, so this covers HTTP APIs in this region.
  statement {
    sid       = "HttpApi"
    actions   = ["apigateway:*"]
    resources = ["arn:aws:apigateway:${var.region}::/apis", "arn:aws:apigateway:${var.region}::/apis/*", "arn:aws:apigateway:${var.region}::/tags/*"]
  }

  statement {
    sid       = "LogGroup"
    actions   = ["logs:*"]
    resources = ["arn:aws:logs:${var.region}:${local.account_id}:log-group:/aws/lambda/${local.prefix}-*"]
  }

  # Terraform lists log groups when refreshing; AWS has no way to scope this.
  statement {
    sid       = "LogGroupList"
    actions   = ["logs:DescribeLogGroups"]
    resources = ["*"]
  }

  # Manage the lab's own roles (Lambda role + this deploy role) and hand the
  # Lambda role to the Lambda service (PassRole). No attaching AWS managed
  # policies, so the pipeline can't grab e.g. AdministratorAccess.
  statement {
    sid = "LabRoles"
    actions = [
      "iam:CreateRole", "iam:DeleteRole", "iam:GetRole", "iam:UpdateRole",
      "iam:UpdateAssumeRolePolicy", "iam:TagRole", "iam:UntagRole",
      "iam:PutRolePolicy", "iam:GetRolePolicy", "iam:DeleteRolePolicy",
      "iam:ListRolePolicies", "iam:ListAttachedRolePolicies",
      "iam:ListInstanceProfilesForRole", "iam:PassRole",
    ]
    resources = ["arn:aws:iam::${local.account_id}:role/${local.prefix}-*"]
  }

  statement {
    sid = "GitHubOidcProvider"
    actions = [
      "iam:GetOpenIDConnectProvider", "iam:CreateOpenIDConnectProvider",
      "iam:DeleteOpenIDConnectProvider", "iam:TagOpenIDConnectProvider",
      "iam:UntagOpenIDConnectProvider", "iam:UpdateOpenIDConnectProviderThumbprint",
      "iam:AddClientIDToOpenIDConnectProvider", "iam:RemoveClientIDFromOpenIDConnectProvider",
    ]
    resources = ["arn:aws:iam::${local.account_id}:oidc-provider/token.actions.githubusercontent.com"]
  }

  # Needed to look up the provider in shared-account mode.
  statement {
    sid       = "GitHubOidcProviderList"
    actions   = ["iam:ListOpenIDConnectProviders"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "deploy" {
  count = local.cicd_enabled ? 1 : 0

  name   = "${local.prefix}-deploy"
  role   = aws_iam_role.deploy[0].id
  policy = data.aws_iam_policy_document.deploy_permissions[0].json
}
