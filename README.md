# From Circuits to Cloud: Taking Your First Step

Build a personal profile page with a live visitor counter on AWS: a React app on
S3 (static website hosting), an API on API Gateway + Lambda + DynamoDB, all made with Terraform
and deployed by GitHub Actions.

```
Browser ──HTTP──> S3 website bucket (React app)                      Lab 1
   └── JavaScript ──GET /count──> API Gateway ──> Lambda ──> DynamoDB   Lab 2-3
GitHub pull request / merge ──> GitHub Actions ──OIDC──> AWS         Lab 4
```

Branches: `start` (you fill in the `TODO (Lab N)` parts) and `final` (everything done).
Fell behind? `git checkout final` and run `terraform apply`.

## Before the workshop (at home, not on venue Wi-Fi)

Install and check each one:

| Tool | Check |
|---|---|
| AWS CLI v2 | `aws --version` |
| Terraform 1.10 or newer | `terraform -version` |
| Node.js LTS | `node -v` |
| Git + a GitHub account | `git --version` |
| VS Code + HashiCorp Terraform extension | |

Then clone this repo and run `npm install` inside the `app` folder.

**AWS console (for Lab 0):** accept the invitation email from AWS (check spam) and
set your password before the workshop. No AWS account or card needed.

**AWS login:** you'll get a login card at the workshop. Run `aws configure`, paste its
access key and secret, region `ap-southeast-2`, output `json`, then check with
`aws sts get-caller-identity`. (Using your own AWS account instead? Use your own keys.)

**Windows:** run the commands below in **PowerShell** or **Git Bash** (not `cmd`).
Everything else works the same on Windows, macOS and Linux.

## Lab 0: Click it by hand (AWS console)

First, build a website the manual way, so you know what Terraform automates later.
Use the files in the `console-lab/` folder.

1. Open `console-lab/index.html` in VS Code, change the `EDIT ME` part (your name), save.
2. Sign in to the AWS console with your invitation login, then open the workshop
   project's **AWS Console**. Top right: set the region to **Asia Pacific (Sydney)**.
3. **Create a bucket:** search **S3** → **Create bucket**.
   - Bucket name: `c2c-YOUR_NAME-handmade-` plus 4 random digits, e.g.
     `c2c-student07-handmade-4821` (bucket names are unique worldwide).
   - Untick **Block all public access**, tick the "I acknowledge..." box.
   - **Create bucket**.
4. **Upload:** open your bucket → **Upload** → **Add files** → pick
   `console-lab/index.html` → **Upload**.
5. **Turn on website hosting:** **Properties** tab → **Static website hosting** →
   **Edit** → **Enable** → Index document: `index.html` → **Save changes**.
6. **Let the public read it:** **Permissions** tab → **Bucket policy** → **Edit** →
   paste `console-lab/bucket-policy.json`, replace `YOUR-BUCKET-NAME` with your
   bucket name → **Save changes**.
7. ✅ **Properties** tab → scroll to the bottom → open the **Bucket website endpoint**.
   That's your site, live on AWS!
8. **Delete it by hand:** go back to the bucket list, select your bucket →
   **Empty** (type `permanently delete`) → then **Delete** (type the bucket name).

Count the clicks. In Lab 1, Terraform builds the same kind of site in one command,
the same way every time, and `terraform destroy` removes it in one more.

## Lab 1: Frontend (S3 website)

1. Set `your_name` in `terraform.tfvars` to the `your_name` on your login card
   (e.g. `student07`). Own account: any lowercase name, 3-20 characters.
2. From the repo root:
   ```sh
   terraform init
   terraform plan
   terraform apply
   ```
   While it runs:
3. Edit the `EDIT ME` part of `app/src/App.jsx`, then preview:
   ```sh
   cd app
   npm run dev          # open http://localhost:5173, Ctrl+C to stop
   npm run build
   cd ..
   ```
4. Upload the build (from the repo root):
   ```sh
   aws s3 sync app/dist s3://$(terraform output -raw bucket_name) --delete
   ```
5. ✅ Open `terraform output -raw site_url` in your browser.

## Lab 2: Backend (DynamoDB + Lambda + API Gateway)

1. Fill in the `TODO (Lab 2)` blocks in `backend.tf`, plus the `api_url` output in `outputs.tf`.
2. `terraform apply`
3. ✅ Run this twice; the number goes up:
   ```sh
   curl $(terraform output -raw api_url)/count
   ```
   Got `Internal Server Error` or `Too Many Requests`? The shared workshop account
   runs at most 10 Lambda calls at the same moment. Wait a second and run it again.

   Optional unit test (no AWS needed): `pip install -r lambda/requirements-dev.txt`
   then `python -m pytest lambda/`.

## Lab 3: Connect the page to the API

1. Fill in the `TODO (Lab 3)` CORS block in `backend.tf`, then `terraform apply`.
2. Create `app/.env` with one line (use your own `api_url` output):
   ```
   VITE_API_URL=https://abc123.execute-api.ap-southeast-2.amazonaws.com
   ```
3. Rebuild and upload:
   ```sh
   cd app
   npm run build
   cd ..
   aws s3 sync app/dist s3://$(terraform output -raw bucket_name) --delete
   ```
4. ✅ Refresh the site: the visitor counter increases.

## Lab 4: CI/CD with GitHub Actions

1. **Push to GitHub.** Create a public repo, then commit and push to `main`.
   `.gitignore` keeps state, `node_modules/`, `dist/` and `.env` out of Git.
2. **Move state to S3.**
   ```sh
   cd bootstrap
   terraform init
   terraform apply        # type your_name when asked
   cd ..
   ```
   Paste the `bucket` value from the `backend_block` output into `state.tf`,
   uncomment the block, then run `terraform init -migrate-state` and answer `yes`.
3. **Let GitHub into AWS without keys.** Fill in the `TODO (Lab 4)` blocks in
   `cicd.tf` and the `deploy_role_arn` output, set `github_repo = "owner/repo"` in
   `terraform.tfvars` (workshop login card: also uncomment
   `create_github_oidc_provider = false`, because the speaker already made it),
   then `terraform apply`. In GitHub: **Settings → Secrets and
   variables → Actions → Variables → New repository variable**, name `AWS_ROLE_ARN`,
   value `terraform output -raw deploy_role_arn`.
4. **Turn on the pipeline.** Commit and push all your changes to `main`. Watch the
   **Actions** tab.
5. ✅ Make a branch, change your bio, open a pull request, read the plan, merge,
   and watch the site update.

## Cleanup (never skip this)

```sh
terraform destroy                    # type yes, wait for "Destroy complete!"
cd bootstrap
terraform destroy                    # removes the state bucket
```

Then:
- Check nothing is left (an empty list `[]` means clean; it can take a minute to update):
  ```sh
  aws resourcegroupstaggingapi get-resources --region ap-southeast-2 --tag-filters Key=Owner,Values=YOUR_NAME --query "ResourceTagMappingList[].ResourceARN"
  ```
- Workshop login card: nothing to do, the speaker deletes all workshop logins.
  Own AWS account: delete your lab access key in IAM.
- Delete the `AWS_ROLE_ARN` variable in GitHub.
