###############################################################################
# Azure input variables. Override in terraform.tfvars
# (see terraform.tfvars.example) or with -var="name=value".
###############################################################################

variable "subscription_id" {
  description = "Azure subscription ID (az account show --query id -o tsv). Leave empty to use ARM_SUBSCRIPTION_ID."
  type        = string
  default     = ""
}

variable "location" {
  description = "Azure region. Azure for Students only allows certain regions - if you get a 'RequestDisallowedByPolicy' error, try another (eastus, eastus2, centralus, westus2, westus3)."
  type        = string
  default     = "eastus"
}

variable "project_name" {
  description = "Prefix for resource names. Lowercase letters, numbers, hyphens; max 10 characters (storage account names are limited to 24)."
  type        = string
  default     = "strata"

  validation {
    condition     = can(regex("^[a-z0-9-]{3,10}$", var.project_name))
    error_message = "project_name must be 3-10 characters: lowercase letters, numbers, hyphens."
  }
}

variable "app_file" {
  description = "Path to the app's HTML file, relative to this folder."
  type        = string
  default     = "../../strata/index.html"
}
