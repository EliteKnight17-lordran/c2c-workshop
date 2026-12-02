# Lab 4: CI/CD with GitHub Actions (30 min)

**Goal:** after this lab, nobody runs `terraform apply` from a laptop. You change
your page, open a pull request, read the plan, merge, **approve**, and the
pipeline deploys it.

```
Edit on a branch → Pull request → checks + plan → Merge → plan again → you click Approve → apply + build + upload → Site updated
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

## Step 4: Give GitHub the role, and an "Approve" button

```sh
cd ../cicd
terraform output -raw deploy_role_arn
```

On GitHub, in your repo: **Settings → Secrets and variables → Actions →
Variables → New repository variable**. Name: `AWS_ROLE_ARN`, value: what it printed.

Use the **Variables** tab, not **Secrets**: GitHub opens on Secrets, and the
pipeline only reads Variables. The role ARN is not a password, just the role's
address. To log in, GitHub also needs a signed ID card that only runs from
*your* repo can get, and the role's trust policy (Block 3) checks it.

Then the approval gate. Still in **Settings**: **Environments → New environment**
→ name it `production` (all lowercase) → **Configure environment** → tick
**Required reviewers** → type your GitHub username and pick yourself → **Save
protection rules**.

- An **environment** is GitHub's name for "a place we deploy to". A required
  reviewer means any job that deploys to `production` **stops and waits** until
  that person clicks **Approve**.
- Skip this and the pipeline still works, but it applies without asking.
- Leave **Prevent self-review** unticked: in this lab you are the only reviewer,
  so you must be allowed to approve your own deploys.
- No **Required reviewers** option? Your repo is private. On a free GitHub
  account this only works on **public** repos (Step 1).

## Step 5: Write the pipeline

GitHub Actions runs every file in `.github/workflows/`. In VS Code, right-click
the workshop folder → **New Folder** → `.github/workflows` (with the dot), then
right-click `workflows` → **New File** → `deploy.yml`.

The pipeline has **two jobs** (stages), like two stations on a line:

```
plan  ──(you click Approve)──▶  apply
```

- **plan** runs on every pull request and every merge. It saves the plan to a
  file and changes nothing.
- **apply** runs only after a merge, waits for your approval, then applies
  **exactly the plan you read**, not a fresh one.

**Pasting YAML:** indentation is part of the meaning, and only spaces are
allowed. Click at the **very start of an empty line** before you paste each part.
After pasting, every `- run:` and `- uses:` line under `steps:` must line up
exactly, and `plan:` and `apply:` must line up with each other. If VS Code
shifted a part, select it and press `Shift+Tab` (or `Tab`) until it lines up.

### Part 1: when it runs, and the tools the plan job sets up

```yaml
# deploy.yml — Lab 4: the CI/CD pipeline, in two stages.
#
# Stage 1 "plan"  -> runs on every pull request AND every merge to main:
#                    format, validate, plan, test build. Nothing changes in AWS.
# Stage 2 "apply" -> merge to main only, and only after a person clicks
#                    "Approve" on GitHub. It applies EXACTLY the plan from stage 1,
#                    builds the React app with the live API address and uploads it.
#
# Like a test bench before you program the board: the plan is the simulation
# report, and someone signs it off before the real hardware (AWS) is touched.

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
  # ---------------------------------------------------------------------------
  # Stage 1: PLAN — a preview of what would change. Safe to run any time.
  # ---------------------------------------------------------------------------
  plan:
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
- `configure-aws-credentials` is the login: it shows AWS the run's ID card plus
  your `AWS_ROLE_ARN`. AWS checks the card (Block 2) and your repo name (Block 3),
  then hands back keys that expire in about an hour. That's the `***` you see in
  the logs: real keys, but temporary, and never stored in GitHub.
- `terraform fmt -check -recursive` fails the run if any `.tf` file isn't neatly
  formatted: the first, cheapest check.

### Part 2: plan the frontend and the backend

```yaml
      # 1. Frontend: plan, and SAVE the plan to a file called tfplan
      - run: terraform -chdir=frontend init -input=false
      - run: terraform -chdir=frontend validate
      - run: terraform -chdir=frontend plan -input=false -out=tfplan

      # 2. Backend: told which website to trust, then plan and save
      - run: echo "TF_VAR_site_url=$(terraform -chdir=frontend output -raw site_url)" >> "$GITHUB_ENV"
      - run: terraform -chdir=backend init -input=false
      - run: terraform -chdir=backend validate
      - run: terraform -chdir=backend plan -input=false -out=tfplan

      # 3. Show both plans on the run's summary page, where you click "Approve"
      - name: Show the plans on the summary page
        run: |
          {
            echo "## Frontend plan"
            echo '```'
            terraform -chdir=frontend show -no-color tfplan
            echo '```'
            echo "## Backend plan"
            echo '```'
            terraform -chdir=backend show -no-color tfplan
            echo '```'
          } >> "$GITHUB_STEP_SUMMARY"
```

- The same commands you ran by hand in Labs 1 and 3, with `-chdir=frontend`
  meaning "run this in the frontend folder".
- `-out=tfplan` **saves** the plan to a file. Later, `apply` uses this file, so
  what gets built is exactly what you reviewed.
- Before the backend plan, it reads the frontend's `site_url` and hands it to
  the backend as `TF_VAR_site_url`: the same output-to-input you did in Lab 3.
- The last step copies both plans to the run's **summary page**, so you can
  read them right next to the Approve button.

### Part 3: test build, and hand the plans over

```yaml
      # 4. Test build of the React app: catches typos before anyone approves
      - run: echo "VITE_API_URL=$(terraform -chdir=backend output -raw api_url)" >> "$GITHUB_ENV"
      - run: npm ci
        working-directory: frontend/app
      - run: npm run build
        working-directory: frontend/app

      # 5. Hand the saved plans to stage 2 (merge to main only).
      #    The Lambda zip goes too: the backend plan points at it.
      - if: github.event_name == 'push'
        uses: actions/upload-artifact@v7
        with:
          name: plans
          path: |
            frontend/tfplan
            backend/tfplan
            backend/build/lambda.zip
          retention-days: 1 # plans go stale quickly; don't keep them around
```

- A test build of the React app, so a typo fails here and never reaches AWS.
- Each job runs on a fresh, empty server. `upload-artifact` packs the saved plans
  (and the Lambda zip the backend plan points at) so the apply job can use them.

### Part 4: the apply job

Paste this at the very start of an empty line, then check that `apply:` lines up
with `plan:` (two spaces in), not with the `- run:` lines.

```yaml
  # ---------------------------------------------------------------------------
  # Stage 2: APPLY — waits for a human "Approve" click, then changes AWS.
  # ---------------------------------------------------------------------------
  apply:
    needs: plan # only after stage 1 passed
    if: github.event_name == 'push'
    # The "production" environment has a required reviewer (set up in Step 4),
    # so this job pauses with a "Review deployments" button until you approve.
    environment: production
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7

      - uses: aws-actions/configure-aws-credentials@v6
        with:
          role-to-assume: ${{ vars.AWS_ROLE_ARN }}
          aws-region: ap-southeast-2

      - uses: hashicorp/setup-terraform@v4
        with:
          terraform_wrapper: false

      - uses: actions/setup-node@v7
        with:
          node-version: lts/*
          cache: npm
          cache-dependency-path: frontend/app/package-lock.json

      # Get back the exact plans you approved
      - uses: actions/download-artifact@v8
        with:
          name: plans

      # 1. Apply the saved plans. No -auto-approve needed: applying a saved
      #    plan file never asks, because you already approved it on GitHub.
      - run: terraform -chdir=frontend init -input=false
      - run: terraform -chdir=frontend apply -input=false tfplan
      - run: terraform -chdir=backend init -input=false
      - run: terraform -chdir=backend apply -input=false tfplan

      # 2. App (React): the API address is baked in at build time
      - run: echo "VITE_API_URL=$(terraform -chdir=backend output -raw api_url)" >> "$GITHUB_ENV"
      - run: npm ci
        working-directory: frontend/app
      - run: npm run build
        working-directory: frontend/app

      # 3. Upload the built site to the website bucket
      - run: aws s3 sync frontend/app/dist "s3://$(terraform -chdir=frontend output -raw bucket_name)" --delete
```

- `needs: plan` = only after the plan job passed. `if:` = only on a merge, never
  on a pull request.
- `environment: production` is what makes it stop and wait for your Approve
  click (Step 4).
- `terraform apply tfplan` applies the saved plan. No `-auto-approve`: you
  approved it on GitHub instead.
- `retention-days: 1`: the saved plans are deleted after a day. Approve the
  same day, or re-run the workflow for a fresh plan.
- Your repo is public, so anyone can read the plans on the summary page. They
  show resource names and your AWS account ID, which is fine for this lab. Real
  teams keep repos with plans private.
- Then Lab 3 by hand, automated: read `api_url`, build the app with it, upload
  with `aws s3 sync`.

Save. From the workshop folder, tidy the Terraform files, then send everything
to GitHub:

```sh
cd ..
terraform fmt -recursive   # tidy first: the pipeline's first check fails on untidy files
git add -A
git commit -m "Lab 4: CI/CD"
git push
```

In **Actions**, open the run. The **plan** job goes green in about a minute and
**apply** shows *Waiting*. Click **Review deployments**, scroll the summary to
read the plans, then tick `production` → **Approve and deploy**.

✅ About a minute later **apply** is green: it applied `frontend` and `backend`,
built the app and uploaded it. (`cicd/terraform.tfstate` is not committed, and
that's correct.)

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
only the **plan** job runs (plan + test build), and it changes **nothing** in
AWS. **apply** shows as skipped. Read the plan on the run's summary page.

Then **Merge pull request**. The new run plans again, then waits for you. Read
the plan, click **Review deployments → Approve and deploy**, and refresh your
site when it's green: the new bio is live.

Want to see the brake work? On the next merge click **Reject** instead: the run
stops and AWS is untouched.

**Teaching point:** the plan is your simulation report. Nothing reaches the real
hardware (AWS) until a person has read it and signed it off.

## If something goes wrong

| Problem | Fix |
|---|---|
| `github_repo must look like "owner/repo"` | Use `owner/repo` only: no `https://`, no `.git` |
| Actions shows nothing after Step 5 | The file must be exactly `.github/workflows/deploy.yml` (with the dot, `.yml`), committed and pushed |
| Actions: "Invalid workflow file" or a YAML error | An indentation slip: compare the line it names with the guide; spaces only, no tabs |
| Actions: run "skipped" | `AWS_ROLE_ARN` variable missing or misspelled, or saved under **Secrets** instead of **Variables** (Step 4) |
| `upload-artifact` fails: `an artifact with this name already exists` | A part was pasted twice (usually Part 3). In `deploy.yml`, keep only one `# 4. Test build` and one `# 5. Hand the saved plans` block, then commit and push |
| Actions fails at `terraform fmt -check` | A file isn't tidy (often a leftover space in `cicd/terraform.tfvars`). Run `terraform fmt -recursive` in the workshop folder, commit, push |
| `apply` runs without waiting for approval | The environment must be named exactly `production`, with you as a **Required reviewer** (Step 4) |
| `apply` waits but there's no Approve button for you | Add yourself as the reviewer of `production` (Step 4); only the listed reviewers can approve |
| `apply` fails with `Saved plan is stale` | Something changed AWS after the plan ran. Re-run the whole workflow (**Re-run all jobs**) and approve the new plan |
| Other runs sit in *Pending*, or show as *Cancelled* | One run is waiting for your approval and `concurrency: deploy` lets only one run at a time. Only the newest waiting run is kept: GitHub cancels older waiting ones. Approve or reject the first run, then re-run the one you need |
| `apply` fails at *Download artifact*: `Artifact not found` | The saved plans are kept for 1 day only. **Re-run all jobs** and approve the new plan |
| Actions: `Not authorized to perform sts:AssumeRoleWithWebIdentity` | `github_repo` must match your repo exactly (capital letters too); fix it and `terraform apply` in `cicd` |
| Actions fails at `terraform init` | `state.tf` missing or not committed in `frontend` or `backend` |
| Actions fails at `npm ci` | `frontend/app/package-lock.json` is missing from the repo; commit it |
| Push asks for a password | Use a personal access token (see Step 1) |
| Fell behind | `git checkout final -- cicd/main.tf cicd/outputs.tf .github/workflows/deploy.yml` |
