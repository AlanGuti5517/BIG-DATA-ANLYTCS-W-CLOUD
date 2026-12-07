###############################################################################
# AWS input variables. Override any of these in terraform.tfvars
# (see terraform.tfvars.example) or with -var="name=value".
###############################################################################

variable "aws_region" {
  description = "AWS region for the S3 bucket. CloudFront itself is global."
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Prefix used in resource names. Lowercase letters, numbers and hyphens only (S3 naming rules)."
  type        = string
  default     = "strata"

  validation {
    condition     = can(regex("^[a-z0-9-]{3,40}$", var.project_name))
    error_message = "project_name must be 3-40 characters: lowercase letters, numbers, hyphens."
  }
}

variable "app_file" {
  description = "Path to the app's HTML file, relative to this folder."
  type        = string
  default     = "../../strata/index.html"
}

variable "cloudfront_price_class" {
  description = "PriceClass_100 (US/Canada/Europe, cheapest), PriceClass_200, or PriceClass_All."
  type        = string
  default     = "PriceClass_100"
}
