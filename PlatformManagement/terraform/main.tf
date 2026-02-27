# =============================================================================
# Platform Management – Main
# Creates RG, spoke VNet, subnets, NSGs, RBAC, peering, UDR, tags
# =============================================================================

locals {
  # Standard tags applied to every resource
  common_tags = merge(var.tags, {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "Terraform-PlatformManagement"
    Provisioned = timestamp()
  })

  # Parse comma-separated UPNs into lists
  owner_upns  = [for u in split(",", var.team_owners) : trimspace(u) if trimspace(u) != ""]
  member_upns = [for u in split(",", var.team_members) : trimspace(u) if trimspace(u) != ""]

  # Subnet layout within the VNet address space
  # Assumes /23 → gives us room for multiple /27 subnets
  vnet_prefix_parts = split("/", var.vnet_address_space)
  vnet_base         = local.vnet_prefix_parts[0]

  deploy_peering = var.hub_vnet_resource_id != ""
}

# ---------------------------------------------------------------------------
# 1. Resource Group
# ---------------------------------------------------------------------------
resource "azurerm_resource_group" "this" {
  name     = var.resource_group_name
  location = var.location
  tags     = local.common_tags
}

# ---------------------------------------------------------------------------
# 2. Spoke Virtual Network
# ---------------------------------------------------------------------------
resource "azurerm_virtual_network" "spoke" {
  name                = "vnet-${var.project_name}-${var.environment}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  address_space       = [var.vnet_address_space]
  tags                = local.common_tags
}

# ---------------------------------------------------------------------------
# 2.1 Subnets
# ---------------------------------------------------------------------------

# Private Endpoints subnet
resource "azurerm_subnet" "pe" {
  name                              = "pe-subnet"
  resource_group_name               = azurerm_resource_group.this.name
  virtual_network_name              = azurerm_virtual_network.spoke.name
  address_prefixes                  = [cidrsubnet(var.vnet_address_space, 4, 0)] # /27
  private_endpoint_network_policies = "Enabled"
}

# AI Agent subnet
resource "azurerm_subnet" "agent" {
  name                 = "agent-subnet"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.spoke.name
  address_prefixes     = [cidrsubnet(var.vnet_address_space, 4, 1)] # /27
}

# Container Apps Environment subnet
resource "azurerm_subnet" "aca" {
  name                 = "aca-env-subnet"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.spoke.name
  address_prefixes     = [cidrsubnet(var.vnet_address_space, 4, 2)] # /27

  delegation {
    name = "aca-delegation"
    service_delegation {
      name    = "Microsoft.App/environments"
      actions = ["Microsoft.Network/virtualNetworks/subnets/action"]
    }
  }
}

# DevOps Build Agents subnet
resource "azurerm_subnet" "devops_agents" {
  name                 = "devops-agents-subnet"
  resource_group_name  = azurerm_resource_group.this.name
  virtual_network_name = azurerm_virtual_network.spoke.name
  address_prefixes     = [cidrsubnet(var.vnet_address_space, 4, 3)] # /27
}

# ---------------------------------------------------------------------------
# 2.2 Network Security Groups
# ---------------------------------------------------------------------------

resource "azurerm_network_security_group" "pe" {
  name                = "nsg-pe-${var.project_name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = local.common_tags

  # Default: deny all inbound from internet
  security_rule {
    name                       = "DenyInternetInbound"
    priority                   = 4096
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_port_range          = "*"
    destination_port_range     = "*"
    source_address_prefix      = "Internet"
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "pe" {
  subnet_id                 = azurerm_subnet.pe.id
  network_security_group_id = azurerm_network_security_group.pe.id
}

resource "azurerm_network_security_group" "agent" {
  name                = "nsg-agent-${var.project_name}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = local.common_tags
}

resource "azurerm_subnet_network_security_group_association" "agent" {
  subnet_id                 = azurerm_subnet.agent.id
  network_security_group_id = azurerm_network_security_group.agent.id
}

# ---------------------------------------------------------------------------
# 2.3 Route Table (forced tunneling via hub firewall)
# ---------------------------------------------------------------------------

resource "azurerm_route_table" "spoke" {
  name                = "rt-${var.project_name}-${var.environment}"
  location            = azurerm_resource_group.this.location
  resource_group_name = azurerm_resource_group.this.name
  tags                = local.common_tags

  route {
    name                   = "default-via-firewall"
    address_prefix         = "0.0.0.0/0"
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = var.hub_firewall_private_ip
  }
}

resource "azurerm_subnet_route_table_association" "pe" {
  subnet_id      = azurerm_subnet.pe.id
  route_table_id = azurerm_route_table.spoke.id
}

resource "azurerm_subnet_route_table_association" "agent" {
  subnet_id      = azurerm_subnet.agent.id
  route_table_id = azurerm_route_table.spoke.id
}

# ---------------------------------------------------------------------------
# 3. VNet Peering (spoke ↔ hub)
# ---------------------------------------------------------------------------

resource "azurerm_virtual_network_peering" "spoke_to_hub" {
  count = local.deploy_peering ? 1 : 0

  name                         = "peer-spoke-to-hub"
  resource_group_name          = azurerm_resource_group.this.name
  virtual_network_name         = azurerm_virtual_network.spoke.name
  remote_virtual_network_id    = var.hub_vnet_resource_id
  allow_virtual_network_access = true
  allow_forwarded_traffic      = true
  use_remote_gateways          = false
}

# NOTE: Hub-to-spoke peering must be created by the hub subscription owner
# or via a cross-subscription deployment. This is typically done separately
# by the platform team. If the service connection has access to the hub sub,
# add a second azurerm_virtual_network_peering resource here.

# ---------------------------------------------------------------------------
# 4. RBAC Role Assignments
# ---------------------------------------------------------------------------

# Look up AAD groups created in the previous pipeline stage
data "azuread_group" "owners" {
  display_name = "sg-${var.project_name}-${var.environment}-owners"
}

data "azuread_group" "members" {
  display_name = "sg-${var.project_name}-${var.environment}-members"
}

data "azuread_group" "readers" {
  display_name = "sg-${var.project_name}-${var.environment}-readers"
}

# Owners → Contributor on RG
resource "azurerm_role_assignment" "owners_contributor" {
  scope                = azurerm_resource_group.this.id
  role_definition_name = "Contributor"
  principal_id         = data.azuread_group.owners.object_id
}

# Members → Reader + specific AI roles on RG
resource "azurerm_role_assignment" "members_reader" {
  scope                = azurerm_resource_group.this.id
  role_definition_name = "Reader"
  principal_id         = data.azuread_group.members.object_id
}

resource "azurerm_role_assignment" "members_cognitive_user" {
  scope                = azurerm_resource_group.this.id
  role_definition_name = "Cognitive Services User"
  principal_id         = data.azuread_group.members.object_id
}

# Readers → Reader on RG
resource "azurerm_role_assignment" "readers_reader" {
  scope                = azurerm_resource_group.this.id
  role_definition_name = "Reader"
  principal_id         = data.azuread_group.readers.object_id
}
