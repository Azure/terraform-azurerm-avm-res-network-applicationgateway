mock_provider "azapi" {
  mock_resource "azapi_resource" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Network/applicationGateways/gateway"
    }
  }
  mock_data "azapi_resource_list" {
    override_during = plan
    defaults = {
      output = {
        results = [{
          id        = "/subscriptions/00000000-0000-0000-0000-000000000000/providers/Microsoft.Authorization/roleDefinitions/acdd72a7-3385-48ef-bd42-f606fba81ae7"
          role_name = "Reader"
        }]
      }
    }
  }
}
mock_provider "random" {
  mock_resource "random_uuid" {
    defaults = {
      result = "00000000-0000-0000-0000-000000000002"
    }
  }
}

variables {
  enable_telemetry = false
  location         = "westus2"
  name             = "gateway"
  parent_id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg"
}

run "named_role_resolves_before_gateway_creation" {
  command = plan

  variables {
    role_assignments = {
      reader = {
        principal_id               = "00000000-0000-0000-0000-000000000001"
        role_definition_id_or_name = "Reader"
      }
    }
  }

  assert {
    condition = (
      data.azapi_resource_list.role_definitions[0].parent_id == var.parent_id &&
      azapi_resource.role_assignments["reader"].body.properties.roleDefinitionId == "/subscriptions/00000000-0000-0000-0000-000000000000/providers/Microsoft.Authorization/roleDefinitions/acdd72a7-3385-48ef-bd42-f606fba81ae7"
    )
    error_message = "The named role must resolve at the parent resource group scope before the gateway ID is available from Azure."
  }
}

run "legacy_defaults_and_gateway_scope" {
  command = apply

  variables {
    lock = { kind = "CanNotDelete" }
    role_assignments = {
      reader = {
        principal_id                     = "00000000-0000-0000-0000-000000000001"
        role_definition_id_or_name       = "rEaDeR"
        skip_service_principal_aad_check = true
        description                      = "Previously ignored"
      }
    }
    diagnostic_settings = {
      primary = {
        workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.OperationalInsights/workspaces/logs"
      }
    }
  }

  assert {
    condition = (
      azapi_resource.lock[0].name == "lock-CanNotDelete" &&
      azapi_resource.lock[0].body.properties.level == "CanNotDelete" &&
      azapi_resource.lock[0].body.properties.notes == "Cannot delete the resource or its child resources." &&
      azapi_resource.lock[0].parent_id == azapi_resource.this.id &&
      azapi_resource.role_assignments["reader"].parent_id == azapi_resource.this.id &&
      azapi_resource.diagnostic_settings["primary"].parent_id == azapi_resource.this.id
    )
    error_message = "Extension resources must retain gateway scope, lock name and notes."
  }

  assert {
    condition = (
      azapi_resource.role_assignments["reader"].body.properties.roleDefinitionId == "/subscriptions/00000000-0000-0000-0000-000000000000/providers/Microsoft.Authorization/roleDefinitions/acdd72a7-3385-48ef-bd42-f606fba81ae7" &&
      azapi_resource.role_assignments["reader"].body.properties.principalType == "ServicePrincipal" &&
      azapi_resource.role_assignments["reader"].body.properties.description == null
    )
    error_message = "Role lookup must be case insensitive, skip-AAD must select ServicePrincipal, and previously ignored descriptions must stay unwired."
  }

  assert {
    condition = (
      azapi_resource.diagnostic_settings["primary"].name == "diag-gateway" &&
      azapi_resource.diagnostic_settings["primary"].body.properties.logAnalyticsDestinationType == "Dedicated" &&
      length(azapi_resource.diagnostic_settings["primary"].body.properties.logs) == 1 &&
      azapi_resource.diagnostic_settings["primary"].body.properties.logs[0].categoryGroup == "allLogs" &&
      azapi_resource.diagnostic_settings["primary"].body.properties.logs[0].enabled &&
      azapi_resource.diagnostic_settings["primary"].body.properties.metrics[0].category == "AllMetrics" &&
      azapi_resource.diagnostic_settings["primary"].body.properties.metrics[0].enabled &&
      azapi_resource.diagnostic_settings["primary"].body.properties.logs[0].retentionPolicy == { days = 0, enabled = false } &&
      azapi_resource.diagnostic_settings["primary"].body.properties.metrics[0].retentionPolicy == { days = 0, enabled = false }
    )
    error_message = "The internal v2 adapter must retain legacy routing defaults and send Azure's disabled retention defaults."
  }
}

run "explicit_empty_categories_and_readonly_lock" {
  command = apply

  variables {
    lock = { kind = "ReadOnly", name = "custom-lock" }
    diagnostic_settings = {
      metrics = {
        name                        = "custom-diag"
        log_categories              = []
        log_groups                  = []
        metric_categories           = ["AllMetrics"]
        storage_account_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Storage/storageAccounts/logstorage"
      }
      logs = {
        log_categories                 = ["ApplicationGatewayAccessLog"]
        log_groups                     = []
        metric_categories              = []
        log_analytics_destination_type = "AzureDiagnostics"
        workspace_resource_id          = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.OperationalInsights/workspaces/logs"
      }
    }
  }

  assert {
    condition = (
      azapi_resource.lock[0].name == "custom-lock" &&
      azapi_resource.lock[0].body.properties.notes == "Cannot delete or modify the resource or its child resources." &&
      length(azapi_resource.diagnostic_settings["metrics"].body.properties.logs) == 0 &&
      length(azapi_resource.diagnostic_settings["logs"].body.properties.metrics) == 0 &&
      azapi_resource.diagnostic_settings["logs"].body.properties.logs[0].category == "ApplicationGatewayAccessLog" &&
      azapi_resource.diagnostic_settings["metrics"].name == "custom-diag"
    )
    error_message = "Explicit empty sets must stay empty, and explicit names/ReadOnly notes must be retained."
  }
}

run "direct_role_id_and_nondefault_destinations" {
  command = apply

  variables {
    role_assignments = {
      delegated = {
        principal_id                           = "00000000-0000-0000-0000-000000000001"
        role_definition_id_or_name             = "/providers/Microsoft.Authorization/roleDefinitions/acdd72a7-3385-48ef-bd42-f606fba81ae7"
        skip_service_principal_aad_check       = true
        principal_type                         = "Group"
        condition                              = "test condition"
        condition_version                      = "2.0"
        delegated_managed_identity_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.ManagedIdentity/userAssignedIdentities/delegated"
      }
    }

    diagnostic_settings = {
      eventhub = {
        event_hub_authorization_rule_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.EventHub/namespaces/events/authorizationRules/send"
        event_hub_name                           = "gateway"
        marketplace_partner_resource_id          = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Datadog/monitors/partner"
      }
    }
  }

  assert {
    condition = (
      length(data.azapi_resource_list.role_definitions) == 0 &&
      azapi_resource.role_assignments["delegated"].body.properties.roleDefinitionId == "/subscriptions/00000000-0000-0000-0000-000000000000/providers/Microsoft.Authorization/roleDefinitions/acdd72a7-3385-48ef-bd42-f606fba81ae7" &&
      azapi_resource.role_assignments["delegated"].body.properties.principalType == "Group" &&
      azapi_resource.role_assignments["delegated"].body.properties.conditionVersion == "2.0" &&
      azapi_resource.role_assignments["delegated"].body.properties.condition == "test condition" &&
      azapi_resource.role_assignments["delegated"].body.properties.delegatedManagedIdentityResourceId == var.role_assignments["delegated"].delegated_managed_identity_resource_id &&
      azapi_resource.diagnostic_settings["eventhub"].body.properties.eventHubName == "gateway" &&
      azapi_resource.diagnostic_settings["eventhub"].body.properties.eventHubAuthorizationRuleId == var.diagnostic_settings["eventhub"].event_hub_authorization_rule_resource_id &&
      azapi_resource.diagnostic_settings["eventhub"].body.properties.marketplacePartnerId == var.diagnostic_settings["eventhub"].marketplace_partner_resource_id
    )
    error_message = "Direct role IDs must avoid lookup, use the configured subscription, preserve explicit principal type and retain destination/ABAC fields."
  }
}

run "extension_operation_controls" {
  command = apply

  variables {
    lock = { kind = "CanNotDelete" }
    role_assignments = {
      reader = {
        principal_id               = "00000000-0000-0000-0000-000000000001"
        role_definition_id_or_name = "/subscriptions/00000000-0000-0000-0000-000000000000/providers/Microsoft.Authorization/roleDefinitions/acdd72a7-3385-48ef-bd42-f606fba81ae7"
      }
    }
    diagnostic_settings = {
      primary = {
        workspace_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.OperationalInsights/workspaces/logs"
      }
    }
    retry = {
      error_message_regex = ["Conflict"]
      interval_seconds    = 3
    }
    timeouts = {
      create = "20m"
      read   = "5m"
      update = "20m"
      delete = "20m"
    }
  }

  assert {
    condition = (
      azapi_resource.lock[0].retry.interval_seconds == 3 &&
      azapi_resource.role_assignments["reader"].retry.error_message_regex[0] == "Conflict" &&
      azapi_resource.diagnostic_settings["primary"].retry.interval_seconds == 3 &&
      azapi_resource.lock[0].timeouts.create == "20m" &&
      azapi_resource.role_assignments["reader"].timeouts.delete == "20m" &&
      azapi_resource.diagnostic_settings["primary"].timeouts.read == "5m"
    )
    error_message = "All extension resources must receive consumer retry and operation-timeout controls."
  }
}
