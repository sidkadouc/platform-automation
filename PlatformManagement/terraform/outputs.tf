# =============================================================================
# Outputs – Platform Management
# =============================================================================

output "resource_group_id" {
  description = "Resource ID of the created resource group."
  value       = azurerm_resource_group.this.id
}

output "resource_group_name" {
  description = "Name of the created resource group."
  value       = azurerm_resource_group.this.name
}

output "vnet_id" {
  description = "Resource ID of the spoke VNet."
  value       = azurerm_virtual_network.spoke.id
}

output "vnet_name" {
  description = "Name of the spoke VNet."
  value       = azurerm_virtual_network.spoke.name
}

output "pe_subnet_id" {
  description = "Subnet ID for private endpoints."
  value       = azurerm_subnet.pe.id
}

output "agent_subnet_id" {
  description = "Subnet ID for AI agents."
  value       = azurerm_subnet.agent.id
}

output "aca_subnet_id" {
  description = "Subnet ID for Container Apps."
  value       = azurerm_subnet.aca.id
}

output "owners_group_id" {
  description = "Object ID of the owners AAD group."
  value       = data.azuread_group.owners.object_id
}

output "members_group_id" {
  description = "Object ID of the members AAD group."
  value       = data.azuread_group.members.object_id
}
