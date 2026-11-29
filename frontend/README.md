# Lab 1: Your website, built with Terraform (25 min)

In Lab 0 you clicked a website together by hand. Now you write the same thing as
code, and Terraform builds it for you. Then you put your own React profile page on it.

```
Browser ──HTTP──> S3 bucket with website hosting ──> your React app's files
```

**Files in this folder**

| File | What it is | You... |
|---|---|---|
| `providers.tf` | Which tools Terraform uses, and the AWS region | read it, don't change |
| `variables.tf` | The settings this project accepts | read it, don't change |
| `terraform.tfvars` | Your values for those settings | edit one line |
| `main.tf` | The website bucket | **create it** (Step 4) |
| `outputs.tf` | Values Terraform prints for you | **create it** (Step 5) |
| `app/` | The React app (ready-made) | edit your name and bio |

Run every command in this lab **inside the `frontend` folder**. In the VS Code
terminal: `cd frontend`.

## Step 1: Log in to AWS from the terminal

Use the keys on your login card:

```sh
aws configure
```

| It asks | You type |
|---|---|
| AWS Access Key ID | the key from your card |
| AWS Secret Access Key | the secret from your card |
| Default region name | `ap-southeast-2` |
| Default output format | `json` |

Check it worked:

```sh
aws sts get-caller-identity
```

✅ The `Arn` line ends in `user/student07` (your card's name).

## Step 2: Put your name in `terraform.tfvars`

Open `frontend/terraform.tfvars` and change `student07` to **the name on your login
card**. Every name in AWS starts with it, so 40 students never collide.

## Step 3: `terraform init`

```sh
terraform init
```

Terraform downloads the AWS provider into a hidden `.terraform` folder (like
installing a vendor toolchain) and checks `.terraform.lock.hcl`, which pins the
exact versions so everyone in the room runs the same thing.

✅ `Terraform has been successfully initialized!`

## Step 4: Create `main.tf`, one block at a time

In VS Code, right-click the `frontend` folder → **New File** → `main.tf`.
Paste each block below at the end of the file, **save**, read what it does,
then run `terraform plan` to see what Terraform would build.

### Block 1: the bucket

```hcl
# Block 1: the bucket that stores the website's files.
resource "aws_s3_bucket" "site" {
  # Bucket names are unique across ALL of AWS, so we add the account ID.
  bucket = "${local.prefix}-site-${local.account_id}"

  # Lets "terraform destroy" delete the bucket even when files are in it.
  force_destroy = true
}
```

- `resource "aws_s3_bucket" "site"` = "I want an S3 bucket; inside this project
  I'll call it `site`". Other blocks refer to it as `aws_s3_bucket.site`.
- `${local.prefix}` and `${local.account_id}` come from `providers.tf`: your
  name plus the 12-digit account number, so the name is unique worldwide.
- Lab 0 equivalent: **Create bucket**.

```sh
terraform plan
```

✅ `Plan: 1 to add, 0 to change, 0 to destroy.` Nothing is built yet: `plan`
is a preview, like simulating your HDL before programming the board.

### Block 2: website hosting

```hcl
# Block 2: turn the bucket into a simple web server.
# (Lab 0: Properties -> Static website hosting -> Enable)
resource "aws_s3_bucket_website_configuration" "site" {
  bucket = aws_s3_bucket.site.id

  index_document {
    suffix = "index.html" # what to serve for http://.../
  }

  # React is a "single-page app": a path like /about isn't a real file.
  # Serving index.html instead lets React show the right page.
  error_document {
    key = "index.html"
  }
}
```

- `bucket = aws_s3_bucket.site.id` connects this block to block 1. Terraform
  sees the connection and knows to build the bucket first.
- Lab 0 equivalent: **Properties → Static website hosting → Enable**.

### Block 3: allow a public policy

```hcl
# Block 3: allow a public read policy on this bucket.
# (Lab 0: untick "Block all public access")
resource "aws_s3_bucket_public_access_block" "site" {
  bucket = aws_s3_bucket.site.id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = false # allow the policy in block 4
  restrict_public_buckets = false
}
```

- AWS blocks public access by default, to protect you. A website is the one
  case where you *want* the public to read the files, so we open only "public
  policy" and keep the old-style ACL switches blocked.
- Lab 0 equivalent: untick **Block all public access**.

### Block 4: the bucket policy

```hcl
# Block 4: let anyone READ the files, and nothing else.
# (Lab 0: Permissions -> Bucket policy)
resource "aws_s3_bucket_policy" "site" {
  bucket = aws_s3_bucket.site.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "PublicReadWebsite"
      Effect    = "Allow"
      Principal = "*"                           # anyone on the internet
      Action    = "s3:GetObject"                # read files only
      Resource  = "${aws_s3_bucket.site.arn}/*" # every file in this bucket
    }]
  })

  # The public access block (block 3) must allow public policies first.
  depends_on = [aws_s3_bucket_public_access_block.site]
}
```

- This is the same JSON you pasted in Lab 0, written with `jsonencode`.
- `depends_on` tells Terraform the order when it can't see it from the code.

```sh
terraform plan
```

✅ `Plan: 4 to add`. Read the plan: every `+` line is a setting Terraform will apply.

## Step 5: Create `outputs.tf`

New file `frontend/outputs.tf`, paste:

```hcl
# outputs.tf — values Terraform prints after "apply".
# Read one any time with: terraform output -raw <name>

output "site_url" {
  description = "Your website. Open it in a browser. Lab 3 also needs it."
  value       = "http://${aws_s3_bucket_website_configuration.site.website_endpoint}"
}

output "bucket_name" {
  description = "Where to upload the React build with aws s3 sync."
  value       = aws_s3_bucket.site.bucket
}
```

## Step 6: Build it

```sh
terraform apply
```

Type `yes` when asked. In about 30 seconds:

✅ `Apply complete! Resources: 4 added` and your two outputs, `bucket_name` and
`site_url`.

Terraform now keeps a record of what it built in `terraform.tfstate` (like the
netlist of your design). Try `terraform show` to read it. Never edit or delete
that file by hand.

## Step 7: Make the page yours

Open `frontend/app/src/App.jsx` and change the `EDIT ME` part: your name, course,
bio, and optionally a photo (put a file in `app/public/` and write `"/me.jpg"`,
or use your GitHub picture `"https://github.com/YOUR-USERNAME.png"`).

Preview it on your laptop:

```sh
cd app
npm run dev
```

Open http://localhost:5173. Press `Ctrl+C` in the terminal to stop.

## Step 8: Upload your page to AWS

Still in `frontend/app`:

```sh
npm run build
cd ..
aws s3 sync app/dist s3://$(terraform output -raw bucket_name) --delete
```

`npm run build` turns the React code into plain files in `app/dist`.
`aws s3 sync` copies them into your bucket (`--delete` removes old files).

## ✅ Checkpoint

```sh
terraform output -raw site_url
```

Open that address in your browser: your profile page, live on AWS. The browser
says "Not secure" because it is plain HTTP (real sites put a CDN like CloudFront
in front for HTTPS). The counter says "not connected yet": that's Lab 2 and 3.

**Teaching point:** Terraform built the *infrastructure* (the bucket); the app
was deployed separately with `aws s3 sync`. Real teams split it the same way.

## If something goes wrong

| Problem | Fix |
|---|---|
| `aws sts get-caller-identity` fails | Run `aws configure` again; check for extra spaces; check your laptop's clock |
| `your_name must be 3-20 characters` | Use the exact name on your card, lowercase |
| `Error: Unsupported block type` or a `}` error | A block was pasted twice or cut off. Compare with the guide, then `terraform plan` again |
| AccessDenied / "explicit deny" | Region must be `ap-southeast-2` in `aws configure` |
| Blank page | Sync `app/dist`, not `app`; run `npm run build` again |
| Fell behind | `git checkout final -- frontend/main.tf frontend/outputs.tf`, then `terraform apply` |

Next: [Lab 2: the backend](../backend/README.md)
