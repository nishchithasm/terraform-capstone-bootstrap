output "rate_api_endpoint" {
  description = "Invoke URL for GET /rates"
  value       = "${aws_apigatewayv2_api.capstone_api.api_endpoint}/rates"
}
