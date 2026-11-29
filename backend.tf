# backend.tf — Lab 2: the visitor counter API.
#
#   Browser --GET /count--> API Gateway --> Lambda (lambda/app.py) --> DynamoDB
#
# No servers to manage: AWS starts the Lambda function only when a request
# arrives, like a process the OS starts on demand.

# ---------------------------------------------------------------------------
# 1. DynamoDB table: a key-value store, like a giant hash table.
#    Key "id" goes in, the item (with our "visits" number) comes out.
# ---------------------------------------------------------------------------
resource "aws_dynamodb_table" "counter" {
  name         = "${local.prefix}-counter"
  billing_mode = "PAY_PER_REQUEST" # pay per read/write, nothing per hour
  hash_key     = "id"              # the hash-table key

  attribute {
    name = "id"
    type = "S" # S = string
  }
}

# ---------------------------------------------------------------------------
# 2. IAM role for Lambda: what the function is allowed to do.
#    Least privilege: update ONE table and write its OWN logs. Nothing else.
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"] # only the Lambda service may use this role
    }
  }
}

resource "aws_iam_role" "lambda" {
  name               = "${local.prefix}-lambda"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

data "aws_iam_policy_document" "lambda_permissions" {
  statement {
    sid       = "UpdateCounterTable"
    actions   = ["dynamodb:UpdateItem"]
    resources = [aws_dynamodb_table.counter.arn]
  }

  statement {
    sid       = "WriteOwnLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.counter.arn}:*"]
  }
}

resource "aws_iam_role_policy" "lambda" {
  name   = "${local.prefix}-lambda"
  role   = aws_iam_role.lambda.id
  policy = data.aws_iam_policy_document.lambda_permissions.json
}

# ---------------------------------------------------------------------------
# 3. Log group: where print() output from the function goes (CloudWatch).
#    We create it ourselves so the logs expire after 3 days and
#    "terraform destroy" deletes them too.
# ---------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "counter" {
  name              = "/aws/lambda/${local.prefix}-counter" # Lambda's default log group name
  retention_in_days = 3
}

# ---------------------------------------------------------------------------
# 4. Lambda function: our Python code in lambda/app.py.
# ---------------------------------------------------------------------------
# Zip the code. Terraform re-zips it automatically whenever app.py changes.
data "archive_file" "lambda" {
  type             = "zip"
  source_file      = "${path.module}/lambda/app.py"
  output_path      = "${path.module}/build/lambda.zip"
  output_file_mode = "0666" # same zip on Windows, macOS and Linux, so no surprise redeploys
}

resource "aws_lambda_function" "counter" {
  function_name = "${local.prefix}-counter"
  role          = aws_iam_role.lambda.arn
  handler       = "app.handler" # file app.py, function handler()
  runtime       = "python3.13"
  architectures = ["arm64"] # AWS Graviton: an ARM CPU, cheaper than x86 per request
  memory_size   = 128       # MB. More memory also gives more CPU.
  timeout       = 5         # seconds before AWS stops a stuck request

  filename         = data.archive_file.lambda.output_path
  source_code_hash = data.archive_file.lambda.output_base64sha256 # "code changed?" fingerprint

  environment {
    variables = {
      TABLE_NAME = aws_dynamodb_table.counter.name # app.py reads this
    }
  }

  # Create the log group and permissions before the first run can happen.
  depends_on = [aws_cloudwatch_log_group.counter, aws_iam_role_policy.lambda]
}

# ---------------------------------------------------------------------------
# 5. HTTP API (API Gateway): gives the function a public HTTPS URL.
# ---------------------------------------------------------------------------
resource "aws_apigatewayv2_api" "counter" {
  name          = "${local.prefix}-api"
  protocol_type = "HTTP"

  # CORS (Lab 3): browsers block a page from calling an API on a different
  # domain unless the API says "I trust that page". We trust only our site.
  cors_configuration {
    allow_origins = ["http://${aws_s3_bucket_website_configuration.site.website_endpoint}"]
    allow_methods = ["GET"]
  }
}

# Connect the API to the Lambda function ("proxy" = pass the whole request).
resource "aws_apigatewayv2_integration" "counter" {
  api_id                 = aws_apigatewayv2_api.counter.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.counter.invoke_arn
  payload_format_version = "2.0"
}

# The route: "when someone sends GET /count, call the integration above".
resource "aws_apigatewayv2_route" "count" {
  api_id    = aws_apigatewayv2_api.counter.id
  route_key = "GET /count"
  target    = "integrations/${aws_apigatewayv2_integration.counter.id}"
}

# A stage is a deployed version of the API. "$default" means no extra
# path in the URL, and auto_deploy publishes every change immediately.
resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.counter.id
  name        = "$default"
  auto_deploy = true

  # Rate limit = a cost fuse: at most 10 requests/second (bursts of 20).
  default_route_settings {
    throttling_burst_limit = 20
    throttling_rate_limit  = 10
  }
}

# Let API Gateway (and only our API, only GET /count) run the function.
resource "aws_lambda_permission" "api" {
  statement_id  = "AllowApiGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.counter.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.counter.execution_arn}/*/GET/count"
}
