# main.tf — Labs 2 and 3: the visitor counter API.
#
#   Browser --GET /count--> API Gateway --> Lambda (lambda/app.py) --> DynamoDB
#
# No servers to manage: AWS starts the Lambda function only when a request
# arrives, like a process the OS starts on demand.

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

# Block 3: where the function's logs (print output) go, kept for 3 days.
resource "aws_cloudwatch_log_group" "counter" {
  name              = "/aws/lambda/${local.prefix}-counter"
  retention_in_days = 3
}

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

# Block 6: the HTTP API: a public HTTPS address for the function.
resource "aws_apigatewayv2_api" "counter" {
  name          = "${local.prefix}-api"
  protocol_type = "HTTP"

  # Lab 3: CORS. Browsers block a page from calling an API on another
  # address unless the API says "I trust that page". We trust only our site.
  cors_configuration {
    allow_origins = [var.site_url]
    allow_methods = ["GET"]
  }
}

# Block 7: connect the API to the function ("proxy" = pass the whole request).
resource "aws_apigatewayv2_integration" "counter" {
  api_id                 = aws_apigatewayv2_api.counter.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.counter.invoke_arn
  payload_format_version = "2.0"
}

# Block 8: the route: "GET /count goes to the function".
resource "aws_apigatewayv2_route" "count" {
  api_id    = aws_apigatewayv2_api.counter.id
  route_key = "GET /count"
  target    = "integrations/${aws_apigatewayv2_integration.counter.id}"
}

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

# Block 10: allow API Gateway (only our API, only GET /count) to run the function.
resource "aws_lambda_permission" "api" {
  statement_id  = "AllowApiGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.counter.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.counter.execution_arn}/*/GET/count"
}
