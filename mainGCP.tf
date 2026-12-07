###############################################################################
# Google Cloud Platform - Strata static web app
#
# STATUS: Written, NOT deployed (per the assignment instructions).
#
# What this does:
#   Strata is one static HTML file with no backend, so we host it in a Cloud
#   Storage bucket configured as a website.
#
#   Default (enable_cdn_load_balancer = false):
#     Browser --HTTPS--> storage.googleapis.com/<bucket>/index.html
#     * Simplest and basically free. The bucket's objects are public-read.
#
#   Optional (enable_cdn_load_balancer = true):
#     Browser --HTTP--> Global external Load Balancer + Cloud CDN --> bucket
#     * Gives one static IP and edge caching - this is GCP's equivalent of
#       AWS CloudFront. Turned OFF by default because a forwarding rule costs
#       roughly $18/month even with zero traffic, which would eat student
#       credits. (Adding HTTPS here needs a domain name for a managed cert.)
#
# AWS equivalent:   S3 bucket + CloudFront
# Azure equivalent: Storage Account static website ($web container)
###############################################################################

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # Shared/remote state for a team would live in a GCS bucket, e.g.:
  # backend "gcs" {
  #   bucket = "my-tf-state-bucket"
  #   prefix = "strata"
  # }
}

provider "google" {
  project = var.project_id
  region  = var.region
}

# Labels in GCP = tags in AWS/Azure. Lowercase only.
locals {
  labels = {
    project    = var.project_name
    managed-by = "terraform"
  }
}

#------------------------------------------------------------------------------
# 0. Turn on the APIs we need (new GCP projects have most APIs disabled)
#------------------------------------------------------------------------------
resource "google_project_service" "storage" {
  service            = "storage.googleapis.com"
  disable_on_destroy = false # don't break other things in the project on destroy
}

resource "google_project_service" "compute" {
  count              = var.enable_cdn_load_balancer ? 1 : 0
  service            = "compute.googleapis.com"
  disable_on_destroy = false
}

# Bucket names are global across all of GCP -> random suffix avoids clashes.
resource "random_id" "suffix" {
  byte_length = 4
}

#------------------------------------------------------------------------------
# 1. Cloud Storage bucket that hosts the website
#------------------------------------------------------------------------------
resource "google_storage_bucket" "site" {
  name     = "${var.project_name}-site-${random_id.suffix.hex}"
  location = var.bucket_location # "US" = multi-region, highly available
  labels   = local.labels

  # Let `terraform destroy` remove the bucket even when it still has files.
  force_destroy = true

  # Use IAM only (no per-object ACLs) - simpler and Google's recommendation.
  uniform_bucket_level_access = true

  # Must NOT be "enforced", or the public-read grant below would be refused.
  public_access_prevention = "inherited"

  # Website settings: "/" serves index.html, unknown paths also get the game.
  website {
    main_page_suffix = "index.html"
    not_found_page   = "index.html"
  }

  depends_on = [google_project_service.storage]
}

# Make objects readable by anyone on the internet (it's a public game).
# NOTE: some school/company GCP organizations have a policy
# ("Domain restricted sharing") that blocks "allUsers". If apply fails on
# this resource, that's the reason - use the CDN load balancer option or ask
# the org admin for an exception.
resource "google_storage_bucket_iam_member" "public_read" {
  bucket = google_storage_bucket.site.name
  role   = "roles/storage.objectViewer" # read objects only - can't list or write
  member = "allUsers"
}

# Upload the app. Terraform tracks the file's MD5 hash, so editing
# index.html and running `terraform apply` re-uploads it.
resource "google_storage_bucket_object" "index" {
  name          = "index.html"
  bucket        = google_storage_bucket.site.name
  source        = var.app_file
  content_type  = "text/html; charset=utf-8"
  cache_control = "no-cache" # always fetch the newest version of the game
}

#------------------------------------------------------------------------------
# 2. OPTIONAL: Global load balancer + Cloud CDN in front of the bucket
#    Every resource below has `count`, so nothing is created unless
#    enable_cdn_load_balancer = true.
#------------------------------------------------------------------------------

# A "backend bucket" lets the load balancer serve straight from Cloud Storage.
resource "google_compute_backend_bucket" "site" {
  count       = var.enable_cdn_load_balancer ? 1 : 0
  name        = "${var.project_name}-backend-${random_id.suffix.hex}"
  description = "Strata bucket behind Cloud CDN"
  bucket_name = google_storage_bucket.site.name
  enable_cdn  = true

  depends_on = [google_project_service.compute]
}

# URL map = routing rules. Everything goes to the bucket.
resource "google_compute_url_map" "site" {
  count           = var.enable_cdn_load_balancer ? 1 : 0
  name            = "${var.project_name}-urlmap-${random_id.suffix.hex}"
  default_service = google_compute_backend_bucket.site[0].self_link
}

resource "google_compute_target_http_proxy" "site" {
  count   = var.enable_cdn_load_balancer ? 1 : 0
  name    = "${var.project_name}-http-proxy-${random_id.suffix.hex}"
  url_map = google_compute_url_map.site[0].self_link
}

# One static, global (anycast) public IP address.
resource "google_compute_global_address" "site" {
  count = var.enable_cdn_load_balancer ? 1 : 0
  name  = "${var.project_name}-ip-${random_id.suffix.hex}"

  depends_on = [google_project_service.compute]
}

# Forwarding rule = "listen on IP:80 and send traffic to the proxy".
resource "google_compute_global_forwarding_rule" "site" {
  count                 = var.enable_cdn_load_balancer ? 1 : 0
  name                  = "${var.project_name}-http-rule-${random_id.suffix.hex}"
  ip_address            = google_compute_global_address.site[0].address
  port_range            = "80"
  target                = google_compute_target_http_proxy.site[0].self_link
  load_balancing_scheme = "EXTERNAL_MANAGED"
  labels                = local.labels
}

# To add HTTPS you would own a domain, point it at the IP above, and add:
#   google_compute_managed_ssl_certificate  (domains = ["game.example.com"])
#   google_compute_target_https_proxy       (ssl_certificates = [...])
#   a second forwarding rule on port 443
