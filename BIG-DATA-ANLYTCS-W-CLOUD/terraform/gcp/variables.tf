###############################################################################
# GCP input variables. Set project_id in terraform.tfvars
# (see terraform.tfvars.example) or with -var="project_id=...".
###############################################################################

variable "project_id" {
  description = "Your GCP project ID (not the project name). Find it with: gcloud projects list"
  type        = string
}

variable "region" {
  description = "Default region for the provider."
  type        = string
  default     = "us-central1"
}

variable "bucket_location" {
  description = "Bucket location: a multi-region like US, or a single region like us-central1 (cheaper)."
  type        = string
  default     = "US"
}

variable "project_name" {
  description = "Prefix used in resource names. Lowercase letters, numbers and hyphens only."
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

variable "enable_cdn_load_balancer" {
  description = "Create a global HTTP load balancer with Cloud CDN in front of the bucket (costs money while it exists)."
  type        = bool
  default     = false
}
