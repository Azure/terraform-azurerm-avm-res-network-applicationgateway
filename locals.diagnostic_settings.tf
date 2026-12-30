locals {
  # Preserve the released category-set contract while composing the v2 interface.
  diagnostic_settings = {
    for key, setting in var.diagnostic_settings : key => merge(setting, {
      name = setting.name != null ? setting.name : "diag-${var.name}"
      logs = concat(
        [for category in setting.log_categories : { category = category }],
        [for group in setting.log_groups : { category_group = group }],
      )
      metrics = [for category in setting.metric_categories : { category = category }]
    })
  }
  diagnostic_settings_azapi = {
    for key, setting in module.avm_interfaces.diagnostic_settings_azapi_v2 : key => {
      name = setting.name
      body = {
        properties = merge(setting.body.properties, {
          logs    = coalesce(setting.body.properties.logs, [])
          metrics = coalesce(setting.body.properties.metrics, [])
        })
      }
    }
  }
}
