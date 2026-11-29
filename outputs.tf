# outputs.tf — useful values printed after "terraform apply".
# Read one any time with: terraform output -raw <name>

output "site_url" {
  description = "Open this in your browser (Lab 1)."
  value       = "https://${aws_cloudfront_distribution.site.domain_name}"
}

output "bucket_name" {
  description = "Where the React build is uploaded with aws s3 sync."
  value       = aws_s3_bucket.site.bucket
}

output "distribution_id" {
  description = "Needed to refresh the CloudFront cache (create-invalidation)."
  value       = aws_cloudfront_distribution.site.id
}

output "api_url" {
  description = "Base URL of your API (Lab 2). Try: curl <api_url>/count"
  # api_endpoint has no trailing "/", so api_url + "/count" stays clean.
  value = aws_apigatewayv2_api.counter.api_endpoint
}

output "deploy_role_arn" {
  description = "Lab 4: save this as the GitHub repo variable AWS_ROLE_ARN."
  value       = local.cicd_enabled ? aws_iam_role.deploy[0].arn : "not created yet: set github_repo in terraform.tfvars (Lab 4)"
}
