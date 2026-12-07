###############################################################################
# Azure outputs - printed after `terraform apply`.
###############################################################################

output "website_url" {
  description = "Public HTTPS URL of the game."
  value       = azurerm_storage_account.site.primary_web_endpoint
}

output "storage_account_name" {
  description = "Storage account that hosts the site."
  value       = azurerm_storage_account.site.name
}

output "resource_group_name" {
  description = "Delete this resource group (or run terraform destroy) to remove everything."
  value       = azurerm_resource_group.rg.name
}
