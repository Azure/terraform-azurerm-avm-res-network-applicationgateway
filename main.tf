resource "azapi_resource" "this" {
  location             = var.location
  name                 = var.name
  parent_id            = var.parent_id
  type                 = var.resource_types.network_application_gateways
  body                 = local.resource_body
  ignore_body_changes  = length(var.ignore_body_changes.network_application_gateways) > 0 ? var.ignore_body_changes.network_application_gateways : null
  ignore_null_property = true
  list_unique_id_property = {
    "properties.frontendIPConfigurations"                        = "name"
    "properties.backendAddressPools"                             = "name"
    "properties.backendHttpSettingsCollection"                   = "name"
    "properties.frontendPorts"                                   = "name"
    "properties.backendAddressPools.properties.backendAddresses" = "ipAddress"
  }
  response_export_values = [
    "identity.principalId",
    "identity.tenantId",
  ]
  retry                     = var.retry
  schema_validation_enabled = true
  # Leave sensitive_body_version unset. When its value is unchanged, AzAPI (v2.12 to v2.14) sends sslCertificates as []
  # and removes every certificate. Without it, AzAPI sends the full sensitive_body on each update and hashes it in private state.
  sensitive_body = local.resource_sensitive_body
  tags           = var.tags

  dynamic "identity" {
    for_each = local.managed_identities.system_assigned_user_assigned

    content {
      type         = identity.value.type
      identity_ids = identity.value.user_assigned_resource_ids
    }
  }

  dynamic "timeouts" {
    for_each = var.timeouts == null ? [] : [var.timeouts]

    content {
      create = timeouts.value.create
      read   = timeouts.value.read
      update = timeouts.value.update
      delete = timeouts.value.delete
    }
  }

  lifecycle {
    ignore_changes = [body.properties.firewallPolicy]

    precondition {
      condition     = length(local.legacy_properties_wrapper_paths) == 0
      error_message = "Legacy ARM-style properties wrappers are no longer accepted. Lift every field out of the wrapper and remove it. Invalid consumer paths: ${join(", ", local.legacy_properties_wrapper_paths)}."
    }
    precondition {
      condition     = length(local.invalid_child_reference_shape_paths) == 0
      error_message = "Internal child references must use either id or their nested *_key, not both. Redirect path rule references require path_rule_key together with url_path_map_key and cannot combine id with either key. Invalid references: ${join(", ", local.invalid_child_reference_shape_paths)}."
    }
    precondition {
      condition     = length(local.invalid_child_reference_key_paths) == 0
      error_message = "Internal child reference keys, including parent URL path map keys, must be nonblank single component names without '/'. Invalid references: ${join(", ", local.invalid_child_reference_key_paths)}."
    }
    precondition {
      condition     = length(local.unresolved_child_reference_paths) == 0
      error_message = "Each internal reference key must case-insensitively match exactly one corresponding component's configured name. Path rule keys must identify exactly one URL path map and one path rule within it. Missing or ambiguous references: ${join(", ", local.unresolved_child_reference_paths)}."
    }
  }
}

moved {
  from = azurerm_application_gateway.this
  to   = azapi_resource.this
}

module "avm_interfaces" {
  source  = "Azure/avm-utl-interfaces/azure"
  version = "0.10.2"

  diagnostic_settings_v2                    = local.diagnostic_settings
  enable_telemetry                          = false
  lock                                      = local.lock
  role_assignment_definition_lookup_enabled = false
  role_assignment_definition_scope          = var.parent_id
  role_assignments                          = local.role_assignments
}
