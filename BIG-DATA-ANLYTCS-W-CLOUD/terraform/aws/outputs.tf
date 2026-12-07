###############################################################################
# AWS outputs - printed after `terraform apply`.
###############################################################################

output "website_url" {
  description = "Public HTTPS URL of the game (allow ~5-15 minutes for CloudFront to finish deploying)."
  value       = "https://${aws_cloudfront_distribution.site.domain_name}"
}

output "s3_bucket_name" {
  description = "Private S3 bucket holding index.html."
  value       = aws_s3_bucket.site.id
}

output "cloudfront_distribution_id" {
  description = "Needed to clear the CDN cache: aws cloudfront create-invalidation --distribution-id <id> --paths '/*'"
  value       = aws_cloudfront_distribution.site.id
}
