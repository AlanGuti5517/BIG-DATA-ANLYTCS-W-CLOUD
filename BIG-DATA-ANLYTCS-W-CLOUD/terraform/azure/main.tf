###############################################################################
# Microsoft Azure - Strata static web app  (the cloud we DEPLOY to)
#
# What this does:
#   Strata is one static HTML file with no backend, so we use Azure Storage's
#   built-in "static website" feature:
#
#     Browser --HTTPS--> https://<account>.z13.web.core.windows.net
#                           |
#                           +--> Storage Account, special "$web" container
#
#   * Turning on static website creates a container named "$web".
#     Anything uploaded there is served publicly over HTTPS.
#   * The rest of the storage account stays private.
#   * Cost: pennies per month (storage + bandwidth). Works on Azure for Students.
#
# AWS equivalent: S3 bucket + CloudFront
# GCP equivalent: Cloud Storage bucket website
###############################################################################

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # Shared/remote state for a team would live in an Azure Storage container:
  # backend "azurerm" {
  #   resource_group_name  = "tfstate-rg"
  #   storage_account_name = "tfstate12345"
  #   container_name       = "tfstate"
  #   key                  = "strata.terraform.tfstate"
  # }
}

provider "azurerm" {
  features {}

  # azurerm v4 requires the subscription ID. Get it with:
  #   az account show --query id -o tsv
  # (or leave the variable empty and set ARM_SUBSCRIPTION_ID instead)
  subscription_id = var.subscription_id != "" ? var.subscription_id : null
}

locals {
  tags = {
    Project   = var.project_name
    ManagedBy = "Terraform"
  }
}

# Storage account names: 3-24 chars, lowercase letters/numbers only, and
# unique across ALL of Azure -> add a random suffix.
resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

#------------------------------------------------------------------------------
# 1. Resource group - a folder that holds everything for this project.
#    Deleting it (or `terraform destroy`) cleans up every resource inside.
#------------------------------------------------------------------------------
resource "azurerm_resource_group" "rg" {
  name     = "${var.project_name}-rg"
  location = var.location
  tags     = local.tags
}

#------------------------------------------------------------------------------
# 2. Storage account
#------------------------------------------------------------------------------
resource "azurerm_storage_account" "site" {
  name                     = "${replace(var.project_name, "-", "")}web${random_string.suffix.result}"
  resource_group_name      = azurerm_resource_group.rg.name
  location                 = azurerm_resource_group.rg.location
  account_kind             = "StorageV2" # required for static websites
  account_tier             = "Standard"
  account_replication_type = "LRS" # cheapest: 3 copies in one datacenter
  min_tls_version          = "TLS1_2"

  https_traffic_only_enabled = true

  tags = local.tags
}

# Turn on static website hosting (this creates the "$web" container).
resource "azurerm_storage_account_static_website" "site" {
  storage_account_id = azurerm_storage_account.site.id
  index_document     = "index.html"
  error_404_document = "index.html" # unknown paths still load the game
}

#------------------------------------------------------------------------------
# 3. Upload the app into $web
#------------------------------------------------------------------------------
resource "azurerm_storage_blob" "index" {
  name                   = "index.html"
  storage_account_name   = azurerm_storage_account.site.name
  storage_container_name = "$web"
  type                   = "Block"
  source                 = var.app_file
  content_type           = "text/html; charset=utf-8"
  cache_control          = "no-cache"

  # Changes when index.html changes, so `terraform apply` re-uploads it.
  content_md5 = filemd5(var.app_file)

  # $web only exists after static website is enabled.
  depends_on = [azurerm_storage_account_static_website.site]
}
