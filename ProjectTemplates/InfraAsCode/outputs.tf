# =============================================================================
# Outputs – AI Landing Zone
# =============================================================================

output "resource_group_name" {
  description = "Name of the resource group."
  value       = var.resource_group_name
}

output "vnet_name" {
  description = "Name of the deployed spoke VNet."
  value       = "vnet-${var.project_name}"
}

output "location" {
  description = "Azure region."
  value       = var.location
}

output "project_name" {
  description = "Project identifier."
  value       = var.project_name
}
