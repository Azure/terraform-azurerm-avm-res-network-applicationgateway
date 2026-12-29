locals {
  role_definition_lookup_enabled = anytrue([
    for assignment in var.role_assignments :
    !strcontains(lower(assignment.role_definition_id_or_name), lower(local.role_definition_resource_substring))
  ])
  role_definition_matches = {
    for key, assignment in var.role_assignments : key => (
      strcontains(lower(assignment.role_definition_id_or_name), lower(local.role_definition_resource_substring)) ?
      [assignment.role_definition_id_or_name] :
      distinct([
        for definition in data.azapi_resource_list.role_definitions[0].output.results :
        definition.id if lower(definition.role_name) == lower(assignment.role_definition_id_or_name)
      ])
    )
  }
  role_assignments = {
    for key, assignment in var.role_assignments : key => merge(assignment, {
      name                       = random_uuid.role_assignment_name[key].result
      role_definition_id_or_name = length(local.role_definition_matches[key]) == 1 ? local.role_definition_matches[key][0] : assignment.role_definition_id_or_name
      # The released implementation accepted description but never sent it.
      description    = null
      principal_type = assignment.principal_type != null ? assignment.principal_type : (assignment.skip_service_principal_aad_check ? "ServicePrincipal" : null)
    })
  }
  role_assignment_replacement_selectors = {
    for key, assignment in var.role_assignments : key => {
      scope                                  = lower("${trimsuffix(var.parent_id, "/")}/providers/Microsoft.Network/applicationGateways/${var.name}")
      principal_id                           = lower(assignment.principal_id)
      role_definition                        = lower(assignment.role_definition_id_or_name)
      principal_type                         = assignment.principal_type
      condition                              = assignment.condition
      condition_version                      = assignment.condition_version
      delegated_managed_identity_resource_id = assignment.delegated_managed_identity_resource_id
    }
  }
}
