# =============================================================================
# Variables – AI Landing Zone
# Values are injected by the pipeline or terraform.tfvars
# =============================================================================

# --- Required ---

variable "subscription_id" {
  description = "Azure subscription ID for the workload."
  type        = string
}

variable "resource_group_name" {
  description = "Name of the pre-created resource group (created by PlatformManagement)."
  type        = string
}

variable "location" {
  description = "Azure region for all resources."
  type        = string
  default     = "swedencentral"
}

variable "project_name" {
  description = "Short project identifier used for naming (e.g. 'payai01')."
  type        = string
  validation {
    condition     = can(regex("^[a-z0-9]{3,12}$", var.project_name))
    error_message = "project_name must be 3-12 lowercase alphanumeric characters."
  }
}

# --- VNet (spoke) ---

variable "vnet_address_space" {
  description = "Address space for the spoke VNet. Must not overlap with hub."
  type        = string
  default     = "192.168.0.0/23"
}

variable "hub_vnet_resource_id" {
  description = "Resource ID of the hub VNet for peering."
  type        = string
  default     = ""
}

variable "hub_firewall_private_ip" {
  description = "Private IP of the hub Azure Firewall (for forced tunneling UDR)."
  type        = string
  default     = "10.0.0.4"
}

# --- Feature toggles ---

variable "deploy_ai_foundry" {
  description = "Deploy AI Foundry hub + project."
  type        = bool
  default     = true
}

variable "deploy_container_apps" {
  description = "Deploy Container Apps Environment + Container Registry."
  type        = bool
  default     = false
}

variable "deploy_cosmos_db" {
  description = "Deploy Cosmos DB account."
  type        = bool
  default     = false
}

variable "deploy_search_service" {
  description = "Deploy Azure AI Search."
  type        = bool
  default     = false
}

variable "deploy_bastion" {
  description = "Deploy Azure Bastion for jump-box access."
  type        = bool
  default     = false
}

# --- AI Model ---

variable "ai_model_name" {
  description = "Name of the AI model to deploy (e.g. gpt-4.1, gpt-4o-mini)."
  type        = string
  default     = "gpt-4.1"
}

variable "ai_model_version" {
  description = "Version of the AI model."
  type        = string
  default     = "2025-04-14"
}

variable "ai_model_capacity" {
  description = "Capacity units for the model deployment."
  type        = number
  default     = 1
}

# --- Tags ---

variable "tags" {
  description = "Tags applied to all resources."
  type        = map(string)
  default     = {}
}

variable "enable_telemetry" {
  description = "Enable AVM telemetry."
  type        = bool
  default     = true
}
