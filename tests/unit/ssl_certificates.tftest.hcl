mock_provider "azapi" {
  mock_data "azapi_client_config" {
    defaults = {
      subscription_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000000"
    }
  }
}
mock_provider "azurerm" {}
mock_provider "random" {}

variables {
  enable_telemetry = false
  location         = "westus2"
  name             = "gateway"
  parent_id        = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg"
}

run "omitted_certificates_remain_null" {
  command = apply

  assert {
    condition = (
      azapi_resource.this.body.properties.sslCertificates == null &&
      local.resource_sensitive_body == null
    )
    error_message = "Omitted certificates must not produce a sensitive body."
  }
}

run "empty_certificates_remain_empty" {
  command = apply

  variables {
    ssl_certificates = []
  }

  assert {
    condition = (
      length(azapi_resource.this.body.properties.sslCertificates) == 0 &&
      local.resource_sensitive_body == null
    )
    error_message = "An explicitly empty certificate list must remain empty without a sensitive body."
  }
}

run "key_vault_certificates_have_no_sensitive_body" {
  command = apply

  variables {
    ssl_certificates = [{
      name                = "key-vault"
      key_vault_secret_id = "https://example.vault.azure.net/secrets/certificate"
    }]
  }

  assert {
    condition = (
      azapi_resource.this.body.properties.sslCertificates[0].properties.keyVaultSecretId == "https://example.vault.azure.net/secrets/certificate" &&
      local.resource_sensitive_body == null
    )
    error_message = "Key Vault certificates carry no secrets, so they must not produce a sensitive body."
  }
}

run "sensitive_certificate_inputs_are_accepted" {
  command = plan

  variables {
    ssl_certificates = [{
      name     = "uploaded"
      data     = sensitive("test-certificate-data")
      password = sensitive("test-only-password")
    }]
  }

  assert {
    condition     = nonsensitive(local.resource_sensitive_body.properties.sslCertificates[0].properties.data == "test-certificate-data")
    error_message = "Sensitive certificate inputs must reach the write-only body."
  }
}

run "separates_secrets_from_public_certificate_metadata" {
  command = apply

  variables {
    ssl_certificates = [
      null,
      { name = "metadata-only" },
      {
        name                = "key-vault"
        key_vault_secret_id = "https://example.vault.azure.net/secrets/certificate"
      },
      {
        name     = "uploaded"
        data     = "test-certificate-data"
        password = "test-only-password"
      },
      {
        name     = "empty-password"
        data     = "test-certificate-data"
        password = ""
      },
    ]
  }

  assert {
    condition = alltrue([
      for certificate in azapi_resource.this.body.properties.sslCertificates :
      certificate == null ? true : (
        certificate.properties == null ? true : (
          !contains(keys(certificate.properties), "data") &&
          !contains(keys(certificate.properties), "password")
        )
      )
    ])
    error_message = "Certificate data and passwords must never be present in the persisted body."
  }

  assert {
    condition = alltrue([
      length(local.resource_sensitive_body.properties.sslCertificates) == length(azapi_resource.this.body.properties.sslCertificates),
      local.resource_sensitive_body.properties.sslCertificates[0] == null,
      local.resource_sensitive_body.properties.sslCertificates[1].properties == null,
      azapi_resource.this.body.properties.sslCertificates[2].properties.keyVaultSecretId == "https://example.vault.azure.net/secrets/certificate",
      local.resource_sensitive_body.properties.sslCertificates[3].name == "uploaded",
      local.resource_sensitive_body.properties.sslCertificates[3].properties.data == "test-certificate-data",
      local.resource_sensitive_body.properties.sslCertificates[3].properties.password == "test-only-password",
      local.resource_sensitive_body.properties.sslCertificates[4].properties.password == "",
    ])
    error_message = "The write-only body must match the public list's length and order and preserve names, data, and passwords."
  }

  assert {
    condition     = azapi_resource.this.sensitive_body_version == null
    error_message = "sensitive_body_version must stay unset. With an unchanged version, AzAPI sends sslCertificates as [] and removes every certificate."
  }
}