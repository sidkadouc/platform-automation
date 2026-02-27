# =============================================================================
# AI Landing Zone – Main Configuration
#
# Deploys an AI/ML workload spoke using the AVM pattern module.
# Designed for Platform Landing Zone mode (peered to existing hub).
# =============================================================================

module "naming" {
  source  = "Azure/naming/azurerm"
  version = "0.3.0"
}

# ---------------------------------------------------------------------------
# AI/ML Landing Zone (AVM verified module)
# ---------------------------------------------------------------------------
module "ai_landing_zone" {
  source  = "Azure/avm-ptn-aiml-landing-zone/azurerm"
  version = "0.1.1"

  location            = var.location
  resource_group_name = var.resource_group_name

  # --- Networking (spoke) ---
  vnet_definition = {
    name          = "vnet-${var.project_name}"
    address_space = var.vnet_address_space
  }

  # Platform LZ mode: DNS zones managed by hub, firewall in hub
  flag_platform_landing_zone = true

  # --- AI Foundry ---
  ai_foundry_definition = {
    purge_on_destroy = true
    ai_foundry = {
      # NOTE: create_ai_agent_service disabled due to bug in avm-ptn-aiml-ai-foundry v0.6.0
      # (azapi_resource.ai_agent_capability_host count mismatch). Re-enable after upgrading
      # avm-ptn-aiml-landing-zone from v0.1.1 to v0.4.0+
      create_ai_agent_service = false
    }
    ai_model_deployments = var.deploy_ai_foundry ? {
      "primary-model" = {
        name = var.ai_model_name
        model = {
          format  = "OpenAI"
          name    = var.ai_model_name
          version = var.ai_model_version
        }
        scale = {
          type     = "GlobalStandard"
          capacity = var.ai_model_capacity
        }
      }
    } : {}

    ai_projects = {
      main = {
        name         = "project-${var.project_name}"
        description  = "AI Project for ${var.project_name}"
        display_name = var.project_name
        # NOTE: create_project_connections must match deployed services.
        # Module bug: null search/cosmosdb IDs cause invalid role assignment scopes.
        create_project_connections = var.deploy_cosmos_db || var.deploy_search_service
        cosmos_db_connection = var.deploy_cosmos_db ? {
          new_resource_map_key = "this"
        } : null
        ai_search_connection = var.deploy_search_service ? {
          new_resource_map_key = "this"
        } : null
        storage_account_connection = {
          new_resource_map_key = "this"
        }
      }
    }

    # Dependent services – only define when toggled on
    ai_search_definition = var.deploy_search_service ? {
      this = { enable_diagnostic_settings = false } # Disabled: upstream bug in avm-ptn-aiml-ai-foundry v0.6.0 main.byor.tf mishandles law_definition map
    } : {}

    cosmosdb_definition = var.deploy_cosmos_db ? {
      this = {
        enable_diagnostic_settings = false # Disabled: upstream bug in avm-ptn-aiml-ai-foundry v0.6.0 main.byor.tf mishandles law_definition map
        consistency_level          = "Session"
      }
    } : {}

    key_vault_definition = {
      this = { enable_diagnostic_settings = false } # Disabled: upstream bug in avm-ptn-aiml-ai-foundry v0.6.0 main.byor.tf mishandles law_definition map
    }

    storage_account_definition = {
      this = {
        enable_diagnostic_settings = false # Disabled: upstream bug in avm-ptn-aiml-ai-foundry v0.6.0 main.byor.tf mishandles law_definition map
        shared_access_key_enabled  = false
        endpoints = {
          blob = { type = "blob" }
        }
      }
    }
  }

  # --- App Gateway (disabled by default) ---
  app_gateway_definition = {
    deploy                = false
    backend_address_pools = {}
    backend_http_settings = {}
    frontend_ports        = {}
    http_listeners        = {}
    request_routing_rules = {}
  }

  # --- Bastion ---
  bastion_definition = {}

  # --- Container Apps ---
  container_app_environment_definition = var.deploy_container_apps ? {
    enable_diagnostic_settings = true
  } : {}

  genai_container_registry_definition = var.deploy_container_apps ? {
    enable_diagnostic_settings = true
  } : {}

  # --- Shared services ---
  genai_cosmosdb_definition = var.deploy_cosmos_db ? {
    enable_diagnostic_settings = true
  } : {}

  genai_key_vault_definition = {
    public_network_access_enabled = false
  }

  genai_storage_account_definition = {
    enable_diagnostic_settings = true
  }

  ks_ai_search_definition = var.deploy_search_service ? {
    enable_diagnostic_settings = true
  } : {}

  # Log Analytics – let the module create a new LAW (resource_id=null means create new)
  # NOTE: field is "resource_id" (not "existing_resource_id") at the top-level variable
  law_definition = {}

  enable_telemetry = var.enable_telemetry
}
