# Labs 2 and 3: The visitor counter API

**Lab 2 (35 min):** build an API that counts visitors. **Lab 3 (10 min):** connect
your website to it.

```
Browser ──GET /count──> API Gateway ──> Lambda (lambda/app.py) ──> DynamoDB
```

No servers: AWS starts your Lambda function only when a request arrives, like a
process the OS starts on demand, and you pay per request, not per hour.

**Files in this folder**

| File | What it is | You... |
|---|---|---|
| `lambda/app.py` | The Python code that adds 1 to the count | read it |
| `providers.tf`, `variables.tf` | Tools, region and settings | read them, don't change |
| `terraform.tfvars` | Your values | edit (Lab 2 and Lab 3) |
| `main.tf` | Database, function, API | **create it** |
| `outputs.tf` | The API's address | **create it** |

Run every command **inside the `backend` folder**: `cd ../backend` (from `frontend`).

---

# Lab 2: Build the API

## Step 1: Set up the folder

Open `backend/terraform.tfvars` and change `student07` to your card's name. Then:

```sh
terraform init
```

This folder is a **separate Terraform project** from `frontend`: its own files,
its own state, its own `init`. Real teams split big systems the same way.

## Step 2: Read the code you will deploy

Open `lambda/app.py`. The important part:

```python
result = get_table().update_item(
    Key={"id": "site"},
    UpdateExpression="ADD visits :one",
    ExpressionAttributeValues={":one": 1},
    ReturnValues="UPDATED_NEW",
)
```

One atomic step in the database: "visits = visits + 1, then tell me the result".
Atomic means two visitors at the same moment never get the same number.

## Step 3: Create `main.tf`, one block at a time

New file `backend/main.tf`. Paste each block at the end, save, and read the notes.
Run `terraform plan` whenever you like: the "to add" number grows with each block.

### Block 1: the database (DynamoDB)

```hcl
# Block 1: the database. DynamoDB is a key-value store, like a giant hash
# table: key "id" goes in, the item (with our "visits" number) comes out.
resource "aws_dynamodb_table" "counter" {
  name         = "${local.prefix}-counter"
  billing_mode = "PAY_PER_REQUEST" # pay per read/write, nothing per hour
  hash_key     = "id"              # the hash-table key

  attribute {
    name = "id"
    type = "S" # S = string
  }
}
```

- A DynamoDB table is a **hash table** (Data Structures): `id` is the key.
- `PAY_PER_REQUEST` = no hourly cost, perfect for a lab.

### Block 2: an identity for the function (IAM role)

```hcl
# Block 2: an identity (IAM role) for the Lambda function.
# The "assume role policy" says WHO may use it: only the Lambda service.
resource "aws_iam_role" "lambda" {
  name = "${local.prefix}-lambda"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}
```

- Every piece of code on AWS runs *as* someone. This role is the function's
  identity. The `assume_role_policy` says **who** may use it: only Lambda.

### Block 3: a place for the function's logs

```hcl
# Block 3: where the function's logs (print output) go, kept for 3 days.
resource "aws_cloudwatch_log_group" "counter" {
  name              = "/aws/lambda/${local.prefix}-counter"
  retention_in_days = 3
}
```

- Anything `app.py` prints goes to CloudWatch Logs. Kept 3 days, then deleted.

### Block 4: what the function may do (least privilege)

```hcl
# Block 4: what the role may DO. Least privilege: update ONE table and
# write its OWN logs. Nothing else.
resource "aws_iam_role_policy" "lambda" {
  name = "${local.prefix}-lambda"
  role = aws_iam_role.lambda.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "dynamodb:UpdateItem"
        Resource = aws_dynamodb_table.counter.arn
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.counter.arn}:*"
      },
    ]
  })
}
```

- **Least privilege** (Networks and Security): the function may update **one**
  table and write **its own** logs. If its code had a bug or was hacked, it
  still couldn't touch anything else.

### Block 5: the function itself (Lambda)

```hcl
# Block 5: zip the Python code, then create the Lambda function from it.
data "archive_file" "lambda" {
  type             = "zip"
  source_file      = "${path.module}/lambda/app.py"
  output_path      = "${path.module}/build/lambda.zip"
  output_file_mode = "0666" # same zip on Windows, macOS and Linux
}

resource "aws_lambda_function" "counter" {
  function_name = "${local.prefix}-counter"
  role          = aws_iam_role.lambda.arn
  handler       = "app.handler" # file app.py, function handler()
  runtime       = "python3.13"
  architectures = ["arm64"] # AWS Graviton: an ARM CPU, cheaper than x86
  memory_size   = 128       # MB. More memory also gives more CPU.
  timeout       = 5         # seconds

  filename         = data.archive_file.lambda.output_path
  source_code_hash = data.archive_file.lambda.output_base64sha256 # "code changed?" fingerprint

  environment {
    variables = {
      TABLE_NAME = aws_dynamodb_table.counter.name # app.py reads this
    }
  }

  depends_on = [aws_cloudwatch_log_group.counter, aws_iam_role_policy.lambda]
}
```

- `archive_file` zips `lambda/app.py`. If you change the code, the zip's
  fingerprint (`source_code_hash`) changes and Terraform redeploys it.
- `arm64` = AWS Graviton, an ARM CPU (Computer Architecture: x86 vs ARM).
- `TABLE_NAME` tells the Python code which table to use, without hard-coding it.

### Block 6: the HTTP API

```hcl
# Block 6: the HTTP API: a public HTTPS address for the function.
resource "aws_apigatewayv2_api" "counter" {
  name          = "${local.prefix}-api"
  protocol_type = "HTTP"
}
```

- API Gateway gives your function a public HTTPS address.

### Block 7: connect the API to the function

```hcl
# Block 7: connect the API to the function ("proxy" = pass the whole request).
resource "aws_apigatewayv2_integration" "counter" {
  api_id                 = aws_apigatewayv2_api.counter.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.counter.invoke_arn
  payload_format_version = "2.0"
}
```

### Block 8: the route

```hcl
# Block 8: the route: "GET /count goes to the function".
resource "aws_apigatewayv2_route" "count" {
  api_id    = aws_apigatewayv2_api.counter.id
  route_key = "GET /count"
  target    = "integrations/${aws_apigatewayv2_integration.counter.id}"
}
```

- "When someone sends `GET /count`, run the function". Like a URL route in any
  web framework.

### Block 9: the stage (the live version)

```hcl
# Block 9: the stage: the live version of the API. "$default" = no extra
# path in the address; auto_deploy publishes every change right away.
resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.counter.id
  name        = "$default"
  auto_deploy = true

  # A cost fuse: at most 10 requests per second (bursts of 20).
  default_route_settings {
    throttling_burst_limit = 20
    throttling_rate_limit  = 10
  }
}
```

- The throttle (10 requests per second) is a cost fuse, like a fuse on a circuit.

### Block 10: allow the API to run the function

```hcl
# Block 10: allow API Gateway (only our API, only GET /count) to run the function.
resource "aws_lambda_permission" "api" {
  statement_id  = "AllowApiGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.counter.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.counter.execution_arn}/*/GET/count"
}
```

- Without this, API Gateway gets "access denied" when it calls Lambda. It is
  allowed only for *your* API and only for `GET /count`.

```sh
terraform plan
```

✅ `Plan: 10 to add`.

## Step 4: Create `outputs.tf`

New file `backend/outputs.tf`, paste:

```hcl
# outputs.tf — values Terraform prints after "apply".

output "api_url" {
  description = "Your API's address. Try: curl <api_url>/count"
  value       = aws_apigatewayv2_api.counter.api_endpoint
}
```

## Step 5: Build it

```sh
terraform apply
```

Type `yes`. In about 45 seconds: ✅ `Apply complete! Resources: 10 added` and your `api_url`.

## ✅ Checkpoint: call your API

Run this **twice**:

```sh
curl "$(terraform output -raw api_url)/count"
```

Windows PowerShell: type `curl.exe` instead of `curl`, and keep the double
quotes. Without them PowerShell splits the address and `/count` into two pieces,
and curl calls the wrong address (`{"message":"Not Found"}`).

✅ `{"count": 1}`, then `{"count": 2}`. Your function ran in a tiny VM that AWS
started just for your request.

`Internal Server Error` or `Too Many Requests`? Many students called at the same
moment (the account runs 10 functions at once). Wait a second and run it again.

Optional unit test (no AWS needed): `pip install -r lambda/requirements-dev.txt`,
then `python -m pytest lambda/`. It tests the counter against a fake database,
like a test bench.

---

# Lab 3: Connect your website (10 min)

## Step 1: Tell the website where the API is

Get your API's address:

```sh
terraform output -raw api_url
```

Create a new file `frontend/app/.env` (in VS Code, not with `echo`) with one line,
using your own address:

```
VITE_API_URL=https://abc123.execute-api.ap-southeast-2.amazonaws.com
```

Rebuild and upload the site:

```sh
cd ../frontend/app
npm run build
cd ..
aws s3 sync app/dist s3://$(terraform output -raw bucket_name) --delete
```

Open your site and press **F12** → **Console**. The counter shows an error, and
the console says something like *"blocked by CORS policy"*.

**Why?** Your page lives at one address (the S3 website) and calls another (the
API). Browsers block that unless the API says "I trust that page". This is
**CORS**, a browser security rule.

## Step 2: Make the API trust your website

Copy your site's address (you are in the `frontend` folder):

```sh
terraform output -raw site_url
```

Back in the backend: open `backend/terraform.tfvars`, remove the `# ` in front of
`site_url` and paste your address:

```hcl
site_url = "http://c2c-student07-site-123456789012.s3-website-ap-southeast-2.amazonaws.com"
```

One project's **output** became another project's **input**. Then, in
`backend/main.tf`, add these lines inside **Block 6**, right after
`protocol_type = "HTTP"`:

```hcl
  # Lab 3: CORS. Browsers block a page from calling an API on another
  # address unless the API says "I trust that page". We trust only our site.
  cors_configuration {
    allow_origins = [var.site_url]
    allow_methods = ["GET"]
  }
```

```sh
cd ../backend
terraform apply
```

✅ `1 changed`. Wait about 10 seconds for the change to go live.

## ✅ Checkpoint

Refresh your website: **"You are visitor number N"**. Refresh again: it goes up.
Your frontend and backend are connected.

**Teaching point:** `VITE_API_URL` is baked into the app when you run
`npm run build`. A new API address means a rebuild. Lab 4 automates exactly that.

## If something goes wrong

| Problem | Fix |
|---|---|
| `Plan: 9 to add` instead of 10 | A block is missing; compare with the guide |
| `Reference to undeclared resource` | Blocks pasted out of order, or a block missing above it |
| Counter shows "undefined/count" | `frontend/app/.env` missing or misspelled; fix it and rebuild |
| Still a CORS error after Step 2 | Wait 10 seconds; check `site_url` has no `/` at the end; run `terraform apply` again |
| `site_url must look like http://...` | Paste the exact output, without a `/` at the end |
| Fell behind (Lab 2) | `git checkout final -- backend/main.tf backend/outputs.tf`, then `terraform apply` |

Next: [Lab 4: CI/CD](../cicd/README.md)
