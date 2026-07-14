# ---------------------------------------------------------------------------
# Compute + API layer: fetches exchange rates and writes them into the
# existing table (aws_dynamodb_table.learner_table, defined in main.tf).
# ---------------------------------------------------------------------------

data "aws_iam_role" "lab_role" {
  # AWS Academy Learner Lab accounts cannot create custom IAM roles; this
  # pre-provisioned role is the only one Lambda is permitted to assume here.
  name = "LabRole"
}

data "archive_file" "rate_lookup_zip" {
  type        = "zip"
  source_file = "${path.module}/lambda/rate_lookup.py"
  output_path = "${path.module}/lambda/rate_lookup.zip"
}

resource "aws_secretsmanager_secret" "exchangerate_api_key" {
  name        = "capstone/exchangerate-api-key"
  description = "API key for v6.exchangerate-api.com, consumed by rate_lookup Lambda"
}

resource "aws_secretsmanager_secret_version" "exchangerate_api_key" {
  secret_id     = aws_secretsmanager_secret.exchangerate_api_key.id
  secret_string = jsonencode({ exchangerate_api_key = var.exchangerate_api_key })
}

resource "aws_lambda_function" "rate_lookup" {
  function_name = "capstone-rate-lookup"
  role          = data.aws_iam_role.lab_role.arn
  handler       = "rate_lookup.handler"
  runtime       = "python3.12"
  timeout       = 10

  filename         = data.archive_file.rate_lookup_zip.output_path
  source_code_hash = data.archive_file.rate_lookup_zip.output_base64sha256

  environment {
    variables = {
      TABLE_NAME         = aws_dynamodb_table.learner_table.name
      API_KEY_SECRET_ID  = aws_secretsmanager_secret.exchangerate_api_key.id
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
