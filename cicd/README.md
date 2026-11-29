# Lab 4: CI/CD with GitHub Actions (30 min)

**Goal:** after this lab, nobody runs `terraform apply` from a laptop. You change
your page, open a pull request, read the plan, merge, and the pipeline deploys it.

```
Edit on a branch → Pull request → checks + plan → Merge → apply + build + upload → Site updated
```

**What you create in this lab**

| File | What it is | You... |
|---|---|---|
| `cicd/providers.tf`, `cicd/variables.tf` | Tools, region and settings | read them, don't change |
| `cicd/terraform.tfvars` | Your values | edit |
| `cicd/main.tf` | State bucket + the role GitHub logs in with | **create it** (Step 2) |
| `cicd/outputs.tf` | What you copy into GitHub and the other folders | **create it** (Step 2) |
| `frontend/state.tf`, `backend/state.tf` | Where each project keeps its state | **create them** (Step 3) |
| `.github/workflows/deploy.yml` | The pipeline itself | **create it** (Step 5) |

The `cicd` project is run **once, from your laptop**. Its own state stays on your
laptop (`cicd/terraform.tfstate`): keep it until cleanup.

## Step 1: Put your code on GitHub

1. On github.com: **New repository** → name it (e.g. `c2c-workshop`) →
   **Public** → don't add a README → **Create repository**.
2. In the VS Code terminal, in the **workshop folder** (the one with `frontend`,
   `backend` and `cicd` in it):

```sh
git checkout -b main
git add -A
git commit -m "Labs 1-3"
git remote set-url origin https://github.com/YOUR-USERNAME/YOUR-REPO.git
git push -u origin main
```

(Downloaded the workshop as a zip instead of cloning? Run `git init` first, and
use `git remote add origin ...` instead of `set-url`.)

If git asks you to log in: on Windows a GitHub sign-in window opens; on a Mac,
use a **personal access token** as the password (GitHub → Settings → Developer
settings → Personal access tokens → Tokens (classic), with the `repo` and
`workflow` boxes ticked).

`.gitignore` keeps state files, `node_modules/`, `dist/` and `.env` out of Git.
Never commit keys.

✅ Your code is on GitHub. The **Actions** tab is still empty: there is no
pipeline yet. You write it in Step 5.

## Step 2: Create the CI/CD resources

Open `cicd/terraform.tfvars`: set `your_name`, and remove the `# ` in front of
`github_repo` and put your repo, exactly as in its URL (capital letters matter):

```hcl
github_repo = "juandelacruz/c2c-workshop"
```

```sh
cd cicd
terraform init
```

New file `cicd/main.tf`. Paste each block:

### Block 1: a bucket for Terraform's state

```hcl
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
```

- So far your state files lived on your laptop. GitHub's servers need the
  **same** record, so it moves to this bucket.
- Versioning keeps every old copy: an undo button for your state.

### Block 2: GitHub's ID-card checker (OIDC provider)

```hcl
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
```

- GitHub gives each pipeline run a signed "ID card" (a token). AWS checks the
  signature with this provider. An account can have only one, and the workshop
  account already has it, so this block just looks it up.

### Block 3: the role GitHub logs in as

```hcl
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
```

- **No passwords or keys are stored in GitHub.** Each run shows its ID card,
  AWS checks that it comes from *your* repo, and hands out a key that expires in
  an hour.

### Block 4: what the pipeline may do

```hcl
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
```

- Only the services in this lab, and only resources named `c2c-<your_name>-...`
  wherever AWS lets us say so. Least privilege again.

New file `cicd/outputs.tf`, paste:

```hcl
# outputs.tf — what you copy into GitHub and into the other two projects.

output "deploy_role_arn" {
  description = "Save this in GitHub as the repo variable AWS_ROLE_ARN."
  value       = aws_iam_role.deploy.arn
}

output "frontend_state" {
  description = "Paste this into frontend/state.tf"
  value       = <<-EOT
    terraform {
      backend "s3" {
        bucket       = "${aws_s3_bucket.state.bucket}"
        key          = "frontend.tfstate"
        region       = "${var.region}"
        encrypt      = true
        use_lockfile = true
      }
    }
  EOT
}

output "backend_state" {
  description = "Paste this into backend/state.tf"
  value       = <<-EOT
    terraform {
      backend "s3" {
        bucket       = "${aws_s3_bucket.state.bucket}"
        key          = "backend.tfstate"
        region       = "${var.region}"
        encrypt      = true
        use_lockfile = true
      }
    }
  EOT
}
```

```sh
terraform apply
```

✅ `Apply complete! Resources: 5 added`.

## Step 3: Move the frontend and backend state to the bucket

Terraform calls "where the state is stored" a **backend**. That's a Terraform
word, not our `backend` folder.

Still in `cicd`, print the settings for the frontend:

```sh
terraform output -raw frontend_state
```

Create a new file `frontend/state.tf` and paste what it printed. Then:

```sh
cd ../frontend
terraform init -migrate-state
```

Answer `yes`. ✅ `Successfully configured the backend "s3"!`

Same for the backend:

```sh
cd ../cicd
terraform output -raw backend_state
```

Paste it into a new file `backend/state.tf`, then:

```sh
cd ../backend
terraform init -migrate-state
```

## Step 4: Give GitHub the role

```sh
cd ../cicd
terraform output -raw deploy_role_arn
```

On GitHub, in your repo: **Settings → Secrets and variables → Actions →
Variables → New repository variable**. Name: `AWS_ROLE_ARN`, value: what it printed.

## Step 5: Write the pipeline

GitHub Actions runs every file in `.github/workflows/`. In VS Code, right-click
the workshop folder → **New Folder** → `.github/workflows` (with the dot), then
right-click `workflows` → **New File** → `deploy.yml`.

**Pasting YAML:** indentation is part of the meaning, and only spaces are
allowed. Click at the **very start of an empty line** before you paste each part.
After pasting, every `- run:` and `- uses:` line under `steps:` must line up
exactly. If VS Code shifted a part, select it and press `Shift+Tab` (or `Tab`)
until it lines up.

### Part 1: when it runs, and the tools it sets up

```yaml
# deploy.yml — Lab 4: the CI/CD pipeline.
#
# Pull request -> checks only: format, validate, plan, test build. Nothing changes in AWS.
# Merge to main -> apply frontend/ and backend/, build the React app with the
#                  live API address, upload it to the website bucket.
#
# Like a test bench before you program the board: every change is checked
# first, and only a merged change reaches the real hardware (AWS).

name: deploy

on:
  pull_request:
  push:
    branches: [main]

permissions:
  id-token: write # lets GitHub get a short-lived AWS login (OIDC), no stored keys
  contents: read

concurrency: deploy # never run two deploys at once

jobs:
  deploy:
    # The pipeline stays off until you save the AWS_ROLE_ARN repo variable
    # (Lab 4). Before that, runs show as "skipped" instead of failing.
    if: vars.AWS_ROLE_ARN != ''
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7

      - uses: aws-actions/configure-aws-credentials@v6
        with:
          role-to-assume: ${{ vars.AWS_ROLE_ARN }}
          aws-region: ap-southeast-2

      - uses: hashicorp/setup-terraform@v4
        with:
          terraform_wrapper: false # so terraform output -raw prints clean values

      - uses: actions/setup-node@v7
        with:
          node-version: lts/*
          cache: npm
          cache-dependency-path: frontend/app/package-lock.json

      - run: terraform fmt -check -recursive
```

- `on:` = the triggers: every **pull request**, and every **push to main** (a merge).
- `id-token: write` lets the run ask GitHub for its ID card (Step 2, block 3).
- `if: vars.AWS_ROLE_ARN != ''` keeps the pipeline off until Step 4 is done.
- The `uses:` steps download your code and install the AWS login, Terraform and
  Node.js on GitHub's server, the same tools you installed on your laptop.
- `terraform fmt -check -recursive` fails the run if any `.tf` file isn't neatly
  formatted: the first, cheapest check.

### Part 2: the frontend

```yaml
      # 1. Frontend infrastructure (the website bucket)
      - run: terraform -chdir=frontend init -input=false
      - run: terraform -chdir=frontend validate
      - run: terraform -chdir=frontend plan -input=false
        if: github.event_name == 'pull_request'
      - run: terraform -chdir=frontend apply -auto-approve -input=false
        if: github.event_name == 'push'
```

- The same commands you ran by hand in Lab 1, with `-chdir=frontend` meaning
  "run this in the frontend folder".
- `if:` picks the command: a **pull request** only runs `plan` (a preview);
  a **merge** runs `apply` (the real thing).

### Part 3: the backend

```yaml
      # 2. Backend infrastructure (the API), told which website to trust
      - run: echo "TF_VAR_site_url=$(terraform -chdir=frontend output -raw site_url)" >> "$GITHUB_ENV"
      - run: terraform -chdir=backend init -input=false
      - run: terraform -chdir=backend validate
      - run: terraform -chdir=backend plan -input=false
        if: github.event_name == 'pull_request'
      - run: terraform -chdir=backend apply -auto-approve -input=false
        if: github.event_name == 'push'
```

- First it reads the frontend's `site_url` and hands it to the backend as
  `TF_VAR_site_url`: the same output-to-input you did by hand in Lab 3.

### Part 4: build and upload the app

```yaml
      # 3. App (React): the API address is baked in at build time
      - run: echo "VITE_API_URL=$(terraform -chdir=backend output -raw api_url)" >> "$GITHUB_ENV"
      - run: npm ci
        working-directory: frontend/app
      - run: npm run build
        working-directory: frontend/app

      # 4. Deploy (merge to main only)
      - if: github.event_name == 'push'
        run: aws s3 sync frontend/app/dist "s3://$(terraform -chdir=frontend output -raw bucket_name)" --delete
```

- Lab 3 by hand, automated: read `api_url`, build the app with it, upload with
  `aws s3 sync`. The upload only runs on a merge.

Save. From the workshop folder, send everything to GitHub:

```sh
cd ..
git add -A
git commit -m "Lab 4: CI/CD"
git push
```

✅ In **Actions**, the run goes green in about 1.5 minutes: it applies `frontend`
and `backend`, builds the app and uploads it. (`cicd/terraform.tfstate` is not
committed, and that's correct.)

## ✅ Checkpoint: change your page through a pull request

```sh
git checkout -b update-bio
```

Change your bio in `frontend/app/src/App.jsx`, then:

```sh
git commit -am "Update bio"
git push -u origin update-bio
```

On GitHub: **Compare & pull request** → **Create pull request**. Watch the checks:
the pipeline runs `plan` and a test build, but changes **nothing** in AWS. Read
the plan in the run's log. Then **Merge pull request** and watch the second run
deploy it. Refresh your site: the new bio is live.

**Teaching point:** a pull request is a test bench before you program the board.
Only a reviewed, merged change reaches AWS.

## If something goes wrong

| Problem | Fix |
|---|---|
| `github_repo must look like "owner/repo"` | Use `owner/repo` only: no `https://`, no `.git` |
| Actions shows nothing after Step 5 | The file must be exactly `.github/workflows/deploy.yml` (with the dot, `.yml`), committed and pushed |
| Actions: "Invalid workflow file" or a YAML error | An indentation slip: compare the line it names with the guide; spaces only, no tabs |
| Actions: run "skipped" | `AWS_ROLE_ARN` variable missing or misspelled (Step 4) |
| Actions: `Not authorized to perform sts:AssumeRoleWithWebIdentity` | `github_repo` must match your repo exactly (capital letters too); fix it and `terraform apply` in `cicd` |
| Actions fails at `terraform init` | `state.tf` missing or not committed in `frontend` or `backend` |
| Actions fails at `npm ci` | `frontend/app/package-lock.json` is missing from the repo; commit it |
| Push asks for a password | Use a personal access token (see Step 1) |
| Fell behind | `git checkout final -- cicd/main.tf cicd/outputs.tf .github/workflows/deploy.yml` |
