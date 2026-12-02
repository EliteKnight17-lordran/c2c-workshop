# From Circuits to Cloud: Taking Your First Step

Build your own profile website with a live visitor counter on AWS: first by hand,
then with Terraform, then deployed by your own CI/CD pipeline.

```
Browser ──HTTP──> S3 website (React app)                        frontend/  Lab 1
   └── JavaScript ──GET /count──> API Gateway ──> Lambda ──> DynamoDB   backend/   Lab 2-3
GitHub pull request / merge ──> GitHub Actions ──OIDC──> AWS       cicd/      Lab 4
```

## The labs

| Lab | Time | Folder and guide | You build |
|---|---|---|---|
| 0 | 20 min | [console-lab/](console-lab/README.md) | A website by hand, in the AWS console |
| 1 | 25 min | [frontend/](frontend/README.md) | The same kind of website with Terraform, then your React page on it |
| 2 | 35 min | [backend/](backend/README.md) | The visitor counter API: DynamoDB + Lambda + API Gateway |
| 3 | 10 min | [backend/](backend/README.md#lab-3-connect-your-website-10-min) | Connect the page to the API (CORS) |
| 4 | 30 min | [cicd/](cicd/README.md) | GitHub Actions that check every pull request and deploy every merge |

In Labs 1, 2 and 4 you **create the files yourself** (the `.tf` files and, in Lab 4, the pipeline) and paste the code one
block at a time from the guide, reading what each block does. Branches: `start`
(you create the files) and `final` (all files done, for checking or catching up).

## Before the workshop (at home, not on venue Wi-Fi)

| Tool | Check |
|---|---|
| Git + a GitHub account | `git --version` |
| Node.js LTS | `node -v` |
| Terraform 1.10 or newer | `terraform -version` |
| AWS CLI v2 | `aws --version` |
| VS Code + HashiCorp Terraform extension | |

Then clone this repo and install the app's packages:

```sh
git clone REPO-LINK
cd REPO-FOLDER/frontend/app
npm install
```

**AWS:** accept the invitation email from AWS (your console login for Lab 0). At
the workshop you also get a **login card** with keys for the terminal (Lab 1,
Step 1). You don't need your own AWS account.

**Windows:** use **PowerShell** or **Git Bash** (not `cmd`). Type `curl.exe`
instead of `curl` in PowerShell.

## Cleanup (never skip this)

Destroy in this order (each project keeps its state in the `cicd` bucket, so that
one goes last):

```sh
cd backend
terraform destroy        # type yes
cd ../frontend
terraform destroy
cd ../cicd
terraform destroy        # removes the state bucket and deploy role (skip if you did not reach Lab 4)
```

Check nothing is left (an empty list `[]` means clean; it can take a minute):

```sh
aws resourcegroupstaggingapi get-resources --region ap-southeast-2 --tag-filters Key=Owner,Values=YOUR_NAME --query "ResourceTagMappingList[].ResourceARN"
```

Then, in your GitHub repo's **Settings**, delete the `AWS_ROLE_ARN` variable
(Secrets and variables → Actions) and the `production` environment (Environments). Workshop login card: nothing
else to do, the speaker deletes all workshop logins. Own AWS account: delete your
lab access key in IAM.
