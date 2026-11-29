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
