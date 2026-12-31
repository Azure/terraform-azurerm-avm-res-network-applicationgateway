<!-- BEGIN_TF_DOCS -->
# Azure Application Gateway Terraform Module

This module deploys an Azure Application Gateway using the [AzAPI provider](https://registry.terraform.io/providers/Azure/azapi/latest), with flat Terraform component inputs, an internal ARM-shaped request mapping, and `list_unique_id_property` support for clean plans on shared gateways.

The reusable module also owns locks, role assignments and diagnostic settings
through AzAPI and the AVM interfaces utility. It no longer requires the AzureRM
provider. Most older examples still use AzureRM for their separate supporting
infrastructure; those example dependencies are not dependencies of this module.

The existing diagnostic category-set inputs and `allLogs`/`AllMetrics` defaults
are intentionally retained as a compatibility deviation from the current public
v2 schema, with an internal v2 adapter. See
[extension-resource migration](UPGRADE.md#extension-resource-azapi-migration)
for state moves, lock limitations and outstanding Azure verification.

> [!IMPORTANT]
> As the overall AVM framework is not GA (generally available) yet - the CI framework and test automation is not fully functional and implemented across all supported languages yet - breaking changes are expected, and additional customer feedback is yet to be gathered and incorporated. Hence, modules **MUST NOT** be published at version `1.0.0` or higher at this time.
>
> All module **MUST** be published as a pre-release version (e.g., `0.1.0`, `0.1.1`, `0.2.0`, etc.) until the AVM framework becomes GA.
>
> However, it is important to note that this **DOES NOT** mean that the modules cannot be consumed and utilized. They **CAN** be leveraged in all types of environments (dev, test, prod etc.). Consumers can treat them just like any other IaC module and raise issues or feature requests against them as they learn from the usage of the module. Consumers should also read the release notes for each version, if considering updating to a more recent version of a module to see if there are any considerations or breaking changes etc.

## Flat component inputs (breaking change)

Configure component fields directly beside their `name`, rather than inside a
`properties` wrapper:

```hcl
backend_http_settings_collection = [
  {
    name                  = "backend-http"
    port                  = 80
    protocol              = "Http"
    cookie_based_affinity = "Disabled"
    probe                 = { probe_key = "health" }
  }
]
```

The referenced `health` probe must be declared in `probes`. The same flat shape
applies to other gateway components and to nested load-distribution targets,
Private Link IP configurations, and URL path-map rules. Meaningful objects such
as `connection_draining`, `ssl_policy`, and `probe = { probe_key = ... }` stay
nested. Azure resource-definition `name` fields and existing `{ id = ... }`
references are unchanged.

> [!IMPORTANT]
> This replaces the earlier wrapped input shape. Non-null legacy `properties`
> blocks, including empty blocks and mixtures of wrapped and flat fields, are
> rejected with a migration error. The empty `properties` attribute shown in
> generated types exists only to detect old configurations; it is not a supported
> input format. An explicit `properties = null` has no contents and is treated as
> omitted. Follow [the flat-input migration guide](UPGRADE.md#flat-component-inputs-breaking-change)
> before upgrading.

The module still constructs the ARM `properties` envelopes internally. This
input-only migration does not change Terraform resource addresses or require
state removal/import; review the plan before applying.

## Earlier breaking changes — AzAPI migration

This module has been rewritten from `azurerm_application_gateway` to `azapi_resource`. A `moved` block is included to preserve Terraform state for existing deployments; this block will be removed in a future release. Key breaking changes:

- **AzAPI provider** — the core resource now uses `azapi_resource` instead of `azurerm_application_gateway`
- **Public IP** — `v0.5.3` removed public IP management. Optional management is now available through `public_ip_addresses`, but old counted public IP instances still require an explicit state migration.

### Requirements

| Dependency | Version |
|---|---|
| Terraform | `>= 1.12, < 2.0` |
| AzAPI provider | `~> 2.12` |
| random provider | `~> 3.6` |
| AVM interfaces utility | `0.10.2` |

For the full migration guide including variable mapping and code examples, see [UPGRADE.md](UPGRADE.md).

## Optional public IP management

Public IP creation is opt-in: `public_ip_addresses` defaults to `{}`. Merely
upgrading does not opt into public IP creation. Existing wrapped frontend inputs
must still be migrated to the flat shape.

To create and attach a public IP, supply a named map entry and reference its key
on the frontend. These are arguments to this module:

```hcl
public_ip_addresses = {
  internet_v4 = {
    name       = "pip-appgw-prod-v4"
    ip_version = "IPv4"
  }
}

frontend_ip_configurations = [
  {
    name                  = "public-v4"
    public_ip_address_key = "internet_v4"
  }
]
```

The module resolves the public IP resource ID internally. Optional frontend
fields, such as `private_link_configuration`, are supplied directly beside
`name` and `public_ip_address_key`. The helper
`public_ip_address_key` is not sent to the ARM API.

For an externally managed IP, supply its ID directly on the flat frontend and
omit `public_ip_address_key`:

```hcl
frontend_ip_configurations = [
  {
    name = "public-v4"
    public_ip_address = {
      id = var.existing_public_ip_resource_id
    }
  }
]
```

A frontend cannot select both a managed key and an external IP ID, or combine a
managed public IP with private IP/subnet settings. A managed key must exist and
can be attached to only one frontend. The module does not look up, adopt, modify
or delete an external IP.

Managed IPs use Standard/Regional/Static settings in the gateway's location.
They inherit the gateway's resource group and zones unless overridden, and
merge per-IP tags over module tags. Explicit non-empty IP zones must cover the
gateway's zones; an empty list preserves Azure's default zone selection.
An existing public IP prefix, DDoS settings, DNS settings, IP tags and idle
timeout can also be configured. Prefixes, DDoS plans and resource groups remain
external dependencies.

The map supports one IPv4 and one IPv6 public IP for a dual-stack gateway.
The surrounding subnet, frontend and listener configuration must also support
the selected protocol. This feature does not create listeners, routing rules,
networks or public IP prefixes.

The `public_ip_addresses` output contains only module-managed IPs, indexed by
the same keys. Each entry exposes `resource_id`, `ip_address` and `fqdn`
(`null` without a DNS label).

> [!WARNING]
> Map keys are Terraform resource identities. Removing an entry normally
> schedules its public IP for deletion; changing a key requires a state move
> to preserve ownership. Azure names, address family, prefix and zone changes
> can require replacement and loss of the allocated address. Gateway-scoped
> locks do not protect these separate public IP resources. Follow
> [the ownership migration instructions](UPGRADE.md#public-ip-ownership-migration)
> before switching between managed and external ownership.

### Public IP regression coverage

Run `avm test unit` from the module root for provider-mocked coverage of legacy
frontends, optional creation, IPv4/IPv6 bindings, outputs, advanced IP settings,
unknown values and invalid inputs. Positive cases use mocked apply; invalid
inputs intentionally fail during plan.

`avm test integration` creates billable Azure resources using the isolated
fixture in `tests/integration`. Run it only in an approved test subscription
with the required permissions. It verifies a real managed IPv4 gateway and
independently reads back its IP attachment and outputs. A second plan verifies
retained identity, not a complete zero-change plan. Real upgrade/state-transfer
and dual-stack deployment coverage are still required before claiming those
paths are production-proven.

The integration fixture creates and attaches a network security group when
creating its gateway subnet, including where Azure Policy requires an NSG.
It permits HTTP client traffic and Application Gateway v2 management traffic,
while preserving Azure's default load-balancer probe and outbound rules.
Provider-mocked unit coverage verifies this network configuration without
deploying Azure resources.

## Reference gateway components by key or ID

Nested reference objects for components defined in the same module can use a
type-specific `*_key` selector instead of a manually constructed ARM resource
ID. The key selects the target component's configured `name`
case-insensitively; it is not a separate alias or Terraform map key. Existing
`{ id = ... }` references remain supported without modification.

For example, these module arguments define a probe and reference it from backend
HTTP settings:

```hcl
probes = [
  {
    name                = "health"
    host                = "example.internal"
    interval            = 30
    path                = "/health"
    protocol            = "Http"
    timeout             = 30
    unhealthy_threshold = 3
  }
]

backend_http_settings_collection = [
  {
    name                  = "backend-http"
    cookie_based_affinity = "Disabled"
    port                  = 80
    protocol              = "Http"
    probe                 = { probe_key = "health" }
  }
]
```

Use the target type's key field or `id`, not both. The generated ID preserves
the declaration's actual `name` and casing. Blank keys, keys containing a path
separator, missing targets and ambiguous case-insensitive matches are rejected.
Omitted references, null or empty reference objects, and existing ID-only input
behavior are unchanged.

The selector is based on the target type, not the property role. For example,
`target_listener` uses `{ http_listener_key = "listener" }`, while
`default_backend_http_settings` uses
`{ backend_http_settings_key = "settings" }`. Supported selectors are:

| Target collection | Nested selector |
|---|---|
| `authentication_certificates` | `authentication_certificate_key` |
| `backend_address_pools` | `backend_address_pool_key` |
| `backend_http_settings_collection` | `backend_http_settings_key` |
| `backend_settings_collection` | `backend_settings_key` |
| `entra_jwt_validation_configs` | `entra_jwt_validation_config_key` |
| `frontend_ip_configurations` | `frontend_ip_configuration_key` |
| `frontend_ports` | `frontend_port_key` |
| `http_listeners` | `http_listener_key` |
| `listeners` | `listener_key` |
| `load_distribution_policies` | `load_distribution_policy_key` |
| `private_link_configurations` | `private_link_configuration_key` |
| `probes` | `probe_key` |
| `path_rules` | `path_rule_key` plus the parent `url_path_map_key` |
| `redirect_configurations` | `redirect_configuration_key` |
| `request_routing_rules` | `request_routing_rule_key` |
| `rewrite_rule_sets` | `rewrite_rule_set_key` |
| `ssl_certificates` | `ssl_certificate_key` |
| `ssl_profiles` | `ssl_profile_key` |
| `trusted_client_certificates` | `trusted_client_certificate_key` |
| `trusted_root_certificates` | `trusted_root_certificate_key` |
| `url_path_maps` | `url_path_map_key` |

Path-rule keys are scoped to a URL path map. For example, a redirect
configuration's `path_rules` can contain:

```hcl
path_rules = [
  {
    path_rule_key    = "api"
    url_path_map_key = "routes"
  }
]
```

Both the `routes` URL path map and its `api` path rule must be defined in
`url_path_maps`. A keyed path-rule reference requires both fields. An ID-only
path-rule reference must provide neither key.

External dependencies such as public IPs, subnets and WAF policies still use IDs.
Use an explicit ID for a gateway component that is not declared in this module's
configuration. The module does not query Azure to discover targets.

IDs are constructed from the gateway's `parent_id`, `name` and the known ARM
child-resource type. Do not feed this module's resource ID output back into its
own inputs. Key resolution does not add Terraform resources or change resource
addresses, so adoption is optional and requires no state migration. See
[the optional reference migration guidance](UPGRADE.md#adopting-keyed-references-optional).

## Supported frontend IP configuration

Application Gateway V2 supports the following combinations:

- Private IP and Public IP
- Public IP only
- Private only

> [!IMPORTANT]
> Private link configuration support for tunneling traffic through private endpoints to Application Gateway is unsupported with private-only gateways.

## Private endpoint creation

The `private_endpoints` and `private_endpoints_manage_dns_zone_group` inputs are
currently schema-only compatibility declarations. They do not create private
endpoints or manage DNS zone groups, locks or role assignments. Functional
implementation is tracked in [issue #284](https://github.com/Azure/terraform-azurerm-avm-res-network-applicationgateway/issues/284).

The gateway-side `private_link_configurations` input is separate and remains
supported. Until private endpoint creation is implemented, manage the endpoint
resources outside this module.

## Supported Scenarios

**[Keyed child-reference E2E](examples/named_child_references/README.md)**
Deploys an isolated gateway with type-specific keyed references, verifies the resolved IDs through Azure readback, and supports an equivalent explicit-ID compatibility plan.

**[Default — Simple HTTP Application Gateway](examples/default/README.md)**
A straightforward HTTP Application Gateway for basic web applications or services.

**[Single-site HTTP Application Gateway](examples/simple_http_host_single_site_app_gateway/README.md)**
Routes traffic for a single site behind the gateway.

**[Multi-site HTTP Application Gateway](examples/simple_http_host_multiple_sites_app_gateway/README.md)**
Multi-site hosting enables you to configure more than one web application on the same port using public-facing listeners, directing each website to its own backend pool.

**[Application Gateway Internal](examples/simple_http_app_gateway_internal/README.md)**
Configured with an internal endpoint using a private IP address for the frontend (ILB endpoint).

**[Application Gateway Internal — Private only](examples/front_end_ip_private_custom_name_privateonly/README.md)**
A private-only frontend configuration with a custom frontend IP name.

**[Application Gateway — Private + Public with custom name](examples/front_end_ip_private_custom_name/README.md)**
Dual frontend (private and public) with custom frontend IP configuration names.

**[Web Application Firewall (WAF)](examples/simple_waf_http_app_gateway/README.md)**
Enhances security by inspecting and filtering traffic with custom rules and policies.

**[Application Gateway with Self-Signed SSL (HTTPS)](examples/selfssl_waf_https_app_gateway/README.md)**
Uses self-signed SSL certificates to secure traffic over HTTPS with redirection rules.

**[Application Gateway with SSL via Azure Key Vault](examples/kv_selfssl_waf_https_app_gateway/README.md)**
SSL certificates managed using Azure Key Vault for enhanced security. TLS version defaults to 1.2.

**[Application Gateway with SSL via Azure Key Vault — Private only](examples/kv_selfssl_waf_https_app_gateway_privateonly/README.md)**
Private-only frontend with WAF and SSL certificates managed via Azure Key Vault. TLS version defaults to 1.2.

**[Health Probe monitoring](examples/simple_http_probe_app_gateway/README.md)**
Monitors the health of backend servers and automatically stops sending traffic to unhealthy instances.

**[Rewrite Rules](examples/rewrite_rule/README.md)**
Demonstrates URL and header rewrite rules on the Application Gateway.
