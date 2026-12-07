###############################################################################
# AWS - Strata static web app
#
# STATUS: Written, NOT deployed (per the assignment instructions).
#
# What this does:
#   Strata is a single static file (strata/index.html). It has no server code
#   and no database - the "best score" is kept in the player's browser
#   (localStorage). So on AWS we don't need EC2, containers, or RDS. The
#   cheapest, most standard way to host it is:
#
#     Browser --HTTPS--> CloudFront (CDN) --private--> S3 bucket (index.html)
#
#   * S3 holds the file. The bucket is fully PRIVATE (public access blocked).
#   * CloudFront is the public front door. It gives us a free HTTPS URL
#     (xxxx.cloudfront.net), caches the page at edge locations worldwide,
#     and is the ONLY thing allowed to read from the bucket.
#   * Origin Access Control (OAC) is the mechanism that lets CloudFront sign
#     its requests to S3, and the bucket policy only trusts requests coming
#     from *this* CloudFront distribution.
#
# Azure equivalent: Storage Account static website ($web container) [+ CDN]
# GCP equivalent:   Cloud Storage bucket website [+ HTTPS LB with Cloud CDN]
###############################################################################

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # For a team project you would store state remotely so everyone shares it,
  # e.g. an S3 bucket + DynamoDB lock table. Left as local state for a class
  # project. Example (would need the bucket/table to exist first):
  #
  # backend "s3" {
  #   bucket         = "my-tf-state-bucket"
  #   key            = "strata/terraform.tfstate"
  #   region         = "us-east-1"
  #   dynamodb_table = "terraform-locks"
  # }
}

provider "aws" {
  region = var.aws_region

  # These tags get stamped on every resource so it's easy to find (and
  # delete) everything that belongs to this project in the AWS console.
  default_tags {
    tags = {
      Project   = var.project_name
      ManagedBy = "Terraform"
      Course    = "Big Data Analytics with Cloud"
    }
  }
}

# S3 bucket names are GLOBAL across every AWS account, so we add a random
# suffix to avoid "bucket name already taken" errors.
resource "random_id" "suffix" {
  byte_length = 4
}

#------------------------------------------------------------------------------
# 1. S3 bucket that stores the app's files
#------------------------------------------------------------------------------
resource "aws_s3_bucket" "site" {
  bucket = "${var.project_name}-site-${random_id.suffix.hex}"

  # Lets `terraform destroy` delete the bucket even if it still has files in
  # it. Good for a class project so nothing gets left behind costing money.
  force_destroy = true
}

# Block ALL public access. Visitors never talk to S3 directly - they go
# through CloudFront. (S3 also encrypts objects at rest with SSE-S3 by default.)
resource "aws_s3_bucket_public_access_block" "site" {
  bucket = aws_s3_bucket.site.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Turn off old-style ACLs; access is controlled only by the bucket policy.
resource "aws_s3_bucket_ownership_controls" "site" {
  bucket = aws_s3_bucket.site.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Upload the app itself. `etag = filemd5(...)` makes Terraform notice when
# index.html changes and re-upload it on the next `terraform apply`.
resource "aws_s3_object" "index" {
  bucket        = aws_s3_bucket.site.id
  key           = "index.html"
  source        = var.app_file
  etag          = filemd5(var.app_file)
  content_type  = "text/html; charset=utf-8" # so browsers render it instead of downloading it
  cache_control = "no-cache"                 # always check for a newer version of the game
}

#------------------------------------------------------------------------------
# 2. CloudFront distribution (public HTTPS endpoint + CDN)
#------------------------------------------------------------------------------

# OAC = the identity CloudFront uses to sign requests to the private bucket.
resource "aws_cloudfront_origin_access_control" "site" {
  name                              = "${var.project_name}-oac-${random_id.suffix.hex}"
  description                       = "Lets CloudFront read the private Strata bucket"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# AWS-managed cache policy that's tuned for static content.
data "aws_cloudfront_cache_policy" "caching_optimized" {
  name = "Managed-CachingOptimized"
}

resource "aws_cloudfront_distribution" "site" {
  enabled             = true
  is_ipv6_enabled     = true
  comment             = "Strata static web app"
  default_root_object = "index.html" # visiting "/" serves the game

  # PriceClass_100 = only North America + Europe edge locations (cheapest).
  price_class = var.cloudfront_price_class

  origin {
    origin_id                = "s3-${aws_s3_bucket.site.id}"
    domain_name              = aws_s3_bucket.site.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.site.id
  }

  default_cache_behavior {
    target_origin_id       = "s3-${aws_s3_bucket.site.id}"
    viewer_protocol_policy = "redirect-to-https" # http:// gets bumped to https://
    allowed_methods        = ["GET", "HEAD"]     # read-only site
    cached_methods         = ["GET", "HEAD"]
    compress               = true # gzip/brotli the HTML
    cache_policy_id        = data.aws_cloudfront_cache_policy.caching_optimized.id
  }

  # With a private bucket, S3 answers 403 (not 404) for paths that don't
  # exist. Send those to the game instead of an ugly XML error page.
  custom_error_response {
    error_code            = 403
    response_code         = 200
    response_page_path    = "/index.html"
    error_caching_min_ttl = 10
  }

  custom_error_response {
    error_code            = 404
    response_code         = 200
    response_page_path    = "/index.html"
    error_caching_min_ttl = 10
  }

  restrictions {
    geo_restriction {
      restriction_type = "none" # anyone, anywhere can play
    }
  }

  # Use the free *.cloudfront.net certificate. For a custom domain you'd
  # request an ACM certificate in us-east-1 and set `aliases` above.
  viewer_certificate {
    cloudfront_default_certificate = true
  }
}

#------------------------------------------------------------------------------
# 3. Bucket policy: ONLY this CloudFront distribution may read objects
#------------------------------------------------------------------------------
data "aws_iam_policy_document" "allow_cloudfront" {
  statement {
    sid       = "AllowCloudFrontReadOnly"
    effect    = "Allow"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.site.arn}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    # Without this condition ANY CloudFront distribution (in any account)
    # could read the bucket. This pins it to ours.
    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.site.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "site" {
  bucket = aws_s3_bucket.site.id
  policy = data.aws_iam_policy_document.allow_cloudfront.json

  # The public-access block must exist first, otherwise AWS can reject the
  # policy while the two are being created at the same time.
  depends_on = [aws_s3_bucket_public_access_block.site]
}
