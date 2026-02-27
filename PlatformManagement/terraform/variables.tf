# =============================================================================
# Variables – Platform Management (RG + VNet + RBAC)
# =============================================================================

variable "subscription_id" {
  description = "Azure subscription ID."
  type        = string
}

variable "project_name" {
  description = "Short project identifier (e.g. payai01)."
  type        = string
}

variable "environment" {
  description = "Environment name (dev, staging, prod)."
  type        = string
  default     = "dev"
}

variable "location" {
  description = "Azure region."
  type        = string
  default     = "swedencentral"
}

variable "resource_group_name" {
  description = "Name of the resource group to create."
  type        = string
}

# --- Networking ---

variable "vnet_address_space" {
  description = "Address space for the spoke VNet."
  type        = string
  default     = "192.168.2.0/23"
}

variable "hub_vnet_resource_id" {
  description = "Resource ID of the hub VNet for peering. Leave empty to skip peering."
  type        = string
  default     = ""
}

variable "hub_firewall_private_ip" {
  description = "Private IP of the hub firewall for UDR (forced tunneling)."
  type        = string
  default     = "10.0.0.4"
}

# --- RBAC ---

variable "team_owners" {
  description = "Comma-separated UPNs of team owners (get Contributor on RG)."
  type        = string
  default     = ""
}

variable "team_members" {
  description = "Comma-separated UPNs of team members (get Reader on RG)."
  type        = string
  default     = ""
}

# --- Tags ---

variable "tags" {
  description = "Additional tags to apply."
  type        = map(string)
  default     = {}
}
