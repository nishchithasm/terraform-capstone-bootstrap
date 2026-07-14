terraform {
  required_version = ">= 1.0.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }
}

# Provider auth intentionally omitted here — credentials resolve via the
# standard AWS chain (env vars / shared config / Lab role). Never hardcode
# secrets in this block (see findings.md, finding #1).
provider "aws" {
  region = "us-east-1"
}

variable "exchangerate_api_key" {
  description = "API key for v6.exchangerate-api.com. Pass at apply time via -var or TF_VAR_exchangerate_api_key — never hardcode."
  type        = string
  sensitive   = true
}

resource "aws_dynamodb_table" "learner_table" {
  name         = "LearnerLab-OnDemand-Table"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"

  attribute {
    name = "id"
    type = "S"
  }
}

data "aws_iam_role" "lab_role" {
  # AWS Academy Learner Lab accounts cannot create custom IAM roles; this
  # pre-provisioned role is the only one Lambda is permitted to assume here.
  name = "LabRole"
}

data "archive_file" "lambda_zip" {
  type        = "zip"
  source_file = "${path.module}/lambda/handler.py"
  output_path = "${path.module}/lambda/lambda_function.zip"
}

resource "aws_secretsmanager_secret" "exchangerate_api_key" {
  name        = "capstone/exchangerate-api-key"
  description = "API key for v6.exchangerate-api.com, consumed by the rate-lookup Lambda"
}

resource "aws_secretsmanager_secret_version" "exchangerate_api_key" {
  secret_id     = aws_secretsmanager_secret.exchangerate_api_key.id
  secret_string = jsonencode({ exchangerate_api_key = var.exchangerate_api_key })
}

resource "aws_lambda_function" "rate_lookup" {
  function_name = "capstone-rate-lookup"
  role          = data.aws_iam_role.lab_role.arn
  handler       = "handler.lambda_handler"
  runtime       = "python3.12"
  timeout       = 10

  filename         = data.archive_file.lambda_zip.output_path
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256

  environment {
    variables = {
      TABLE_NAME         = aws_dynamodb_table.learner_table.name
      SECRET_NAME        = aws_secretsmanager_secret.exchangerate_api_key.id
      BASE_CURRENCY      = "USD"
      TRACKED_CURRENCIES = "EUR,GBP,JPY"
    }
  }
}

resource "aws_apigatewayv2_api" "capstone_api" {
  name          = "capstone-rate-api"
  protocol_type = "HTTP"
}

resource "aws_apigatewayv2_integration" "rate_lookup" {
  api_id                 = aws_apigatewayv2_api.capstone_api.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.rate_lookup.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "get_rates" {
  api_id    = aws_apigatewayv2_api.capstone_api.id
  route_key = "GET /rates"
  target    = "integrations/${aws_apigatewayv2_integration.rate_lookup.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.capstone_api.id
  name        = "$default"
  auto_deploy = true
}

resource "aws_lambda_permission" "allow_api_gateway" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.rate_lookup.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.capstone_api.execution_arn}/*/*"
}

output "rate_api_endpoint" {
  description = "Invoke URL for GET /rates"
  value       = "${aws_apigatewayv2_api.capstone_api.api_endpoint}/rates"
}
