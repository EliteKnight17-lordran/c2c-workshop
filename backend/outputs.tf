# outputs.tf — values Terraform prints after "apply".

output "api_url" {
  description = "Your API's address. Try: curl <api_url>/count"
  value       = aws_apigatewayv2_api.counter.api_endpoint
}
