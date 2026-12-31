data "azapi_resource_list" "role_definitions" {
  count = local.role_definition_lookup_enabled ? 1 : 0

  parent_id = var.parent_id
  type      = var.resource_types.authorization_role_definitions
  response_export_values = {
    results = "value[].{id: id, role_name: properties.roleName}"
  }
}

resource "random_uuid" "role_assignment_name" {
  for_each = var.role_assignments

  keepers = local.role_assignment_replacement_selectors[each.key]
}

resource "azapi_resource" "role_assignments" {
  for_each = var.role_assignments

  name                             = random_uuid.role_assignment_name[each.key].result
  parent_id                        = azapi_resource.this.id
  type                             = var.resource_types.authorization_role_assignments
  body                             = module.avm_interfaces.role_assignments_azapi[each.key].body
  ignore_body_changes              = length(var.ignore_body_changes.authorization_role_assignments) > 0 ? var.ignore_body_changes.authorization_role_assignments : null
  ignore_casing                    = true
  ignore_null_property             = true
  replace_triggers_external_values = local.role_assignment_replacement_selectors[each.key]
  response_export_values           = []
  retry                            = var.retry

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
    # Keep the GUID adopted from AzureRM; replacements use a fresh generated GUID.
    ignore_changes = [name]

    precondition {
      condition     = length(local.role_definition_matches[each.key]) == 1
      error_message = "Each role definition name must resolve case-insensitively to exactly one assignable role at the parent resource group scope. Supply a role definition resource ID if the name is missing or ambiguous."
    }
  }
}

moved {
  from = azurerm_role_assignment.this
  to   = azapi_resource.role_assignments
}
