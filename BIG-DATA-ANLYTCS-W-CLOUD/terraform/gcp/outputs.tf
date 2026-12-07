###############################################################################
# GCP outputs - printed after `terraform apply`.
###############################################################################

output "website_url" {
  description = "Public HTTPS URL of the game served straight from Cloud Storage."
  value       = "https://storage.googleapis.com/${google_storage_bucket.site.name}/index.html"
}

output "bucket_name" {
  description = "Cloud Storage bucket holding index.html."
  value       = google_storage_bucket.site.name
}

output "cdn_url" {
  description = "Load balancer + Cloud CDN URL (only when enable_cdn_load_balancer = true; takes a few minutes to start working)."
  value       = var.enable_cdn_load_balancer ? "http://${google_compute_global_address.site[0].address}" : "not enabled"
}
