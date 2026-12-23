# Azure Front Door Platform Module

**Owner**: Platform Team  
**Purpose**: Creates and manages the core Azure Front Door infrastructure

## Responsibilities

This module manages:
- ✅ Front Door Profile
- ✅ Base WAF Policy with managed rules
- ✅ Shared endpoints
- ✅ Security policies (profile-level WAF covering every domain on the profile)
- ✅ Platform-level configuration

## What Teams CANNOT Change

- Front Door SKU
- Base WAF managed rules
- Security policy enforcement
- Shared endpoint names

## Usage

```hcl
module "front_door_platform" {
  source = "./modules/front-door-platform"

  front_door_name     = "company-frontdoor"
  resource_group_name = "rg-platform-networking"
  sku_name            = "Premium_AzureFrontDoor"
  waf_policy_name     = "wafplatform"
  waf_mode            = "Prevention"

  shared_endpoints = {
    shared = {
      name    = "shared-endpoint"
      enabled = true
    }
  }

  tags = {
    ManagedBy   = "Platform-Team"
    Environment = "Shared"
    CostCenter  = "Platform"
  }
}
```

## Deployment

Platform team deploys this module first:

```bash
cd examples/platform-deployment
terraform init
terraform plan
terraform apply
```

## Updates & Maintenance

### Safe Updates
- ✅ Adding new shared endpoints
- ✅ Updating WAF managed rule versions
- ✅ Adding platform-level custom rules
- ✅ Updating tags

### Risky Updates
- ⚠️ Changing SKU (requires planning with teams)
- ⚠️ Changing WAF mode (coordinate with teams)
- ⚠️ Renaming endpoints (breaks team references)

## Profile-level WAF coverage

The shared WAF policy is attached to the **whole Front Door profile** by a single profile-level security policy (`<front_door_name>-waf-profile-policy`, `isProfileLevel = true`). It covers every domain on the profile: the shared endpoints' `*.azurefd.net` domains **and** custom domains that delivery teams add later through `front-door-delivery` in their own Terraform state. Delivery teams don't need to do anything for their domains to be inspected.

`azurerm_cdn_frontdoor_security_policy` can't express profile scope, so the policy is created with `azapi_resource` (`Microsoft.Cdn/profiles/securityPolicies@2026-07-01`). Its ID is exposed as the `waf_security_policy_id` output.

> **Precedence caveat:** Azure evaluates route-level, then domain-level, then profile-level security policies. A domain- or route-level policy attached by someone else **overrides** this baseline for that domain. Consumers must not grant `Microsoft.Cdn/profiles/securityPolicies/write` to delivery teams. The module's own [domain-level WAF policies](#domain-level-waf-policies) use this precedence deliberately.

Endpoint-scoped security policies are no longer created: Azure only allows a WAF policy to be attached to a profile once, and the profile-level policy already covers the `azurefd.net` domains.

## Domain-level WAF policies

Rules that only some applications need (exclusions, a disabled rule, a rule set to `Log`, an `Allow` custom rule) can be applied to just those applications' custom domains instead of the whole profile. Pass them in `waf_domain_policies`; when it is omitted nothing changes.

For each entry the module creates a WAF policy named `<waf_policy_name><key>` with exactly the `managed_rules` and `custom_rules` given, and, when `domain_names` is not empty, a domain-scoped security policy named `<front_door_name>-waf-<key>-policy` that attaches it to those custom domains with `/*`. Domains not listed keep the profile-level policy. The module doesn't combine an entry's rules with the profile policy's rules: build each entry's complete rule list in your own configuration.

> A domain-level policy **replaces** the profile-level policy for its domains. Each entry must therefore contain all the protection those domains need (for example the Default Rule Set, Bot Manager and any rate limit), not just the differences.

Every domain policy uses the profile policy's `waf_mode`, request body inspection (always on), redirect URL and custom block response.

```hcl
waf_domain_policies = {
  orders = {
    domain_names = ["orders-api-domain"] # custom domain resource names on this profile
    managed_rules = [
      {
        type    = "Microsoft_DefaultRuleSet"
        version = "2.2"
        action  = "Block"
        overrides = [{
          rule_group_name = "SQLI"
          rules = [{
            rule_id    = "942200"
            enabled    = true
            action     = "AnomalyScoring"
            exclusions = [{ match_variable = "RequestBodyJsonArgNames", operator = "Equals", selector = "comment" }]
          }]
        }]
      },
      { type = "Microsoft_BotManagerRuleSet", version = "1.1", action = "Block" },
    ]
    custom_rules = [local.rate_limit_rule]
  }
}
```

### Validation and limits

Plans fail before anything is applied when:

- a domain is listed under more than one entry (names are compared case-insensitively), or a domain entry is a host name or resource ID instead of a custom domain resource name;
- a key isn't 1–20 lowercase letters or digits, or is `profile` (reserved for the profile-level security policy's name), or an entry has no managed rule set;
- custom rule names or priorities clash within an entry;
- any policy (profile or domain) exceeds 100 managed rule exclusions (rule-set and per-rule combined), 100 custom rules or 5 RegEx custom rules;
- an entry lists more than 225 domains, or the profile would exceed 200 security policies.

Azure also limits WAF policies to 100 per subscription; each entry adds one.

### Attaching and detaching domains

- **Attach (domain first):** the custom domain must exist on the profile before it is listed (the association references its ID). List it and apply **before** DNS sends traffic to it; until then it is inspected by the profile-level policy.
- **Detach (association first):** remove the domain from `domain_names` and apply **before** the custom domain is deleted or renamed.
- Don't rename a key: it changes the WAF policy name, which recreates the policy and its association.

### Rate limiting

Each WAF policy keeps its own rate-limit counters. A client sending requests to domains covered by different policies is counted separately in each policy, so the aggregate it can reach is higher than one policy's threshold.
## Managed rule exclusions

`waf_managed_rules` supports exclusions at two levels:

- `exclusions` on a rule set: **every** rule in the set skips the selected request element.
- `overrides[].rules[].exclusions`: only that rule skips it. Prefer this for false positives.

Because the profile WAF policy is shared by every domain on the profile, its exclusions can't be limited to a host or path. Keep them as narrow as possible, or scope application-specific exclusions with [domain-level WAF policies](#domain-level-waf-policies).

```hcl
overrides = [{
  rule_group_name = "SQLI"
  rules = [{
    rule_id = "942200", enabled = true, action = "AnomalyScoring"
    exclusions = [{ match_variable = "RequestBodyJsonArgNames", operator = "Equals", selector = "comment" }]
  }]
}]
```

## Provider requirements

This module requires the `Azure/azapi` provider (`>= 2.14.0, < 3.0.0`) alongside `azurerm`. Consumers should declare it and configure it in the root module:

```hcl
terraform {
  required_providers {
    azurerm = { source = "hashicorp/azurerm" }
    azapi   = { source = "Azure/azapi", version = ">= 2.14.0, < 3.0.0" }
  }
}

provider "azapi" {}
```

azapi uses the same authentication as azurerm (`ARM_CLIENT_ID`/`ARM_CLIENT_SECRET`/`ARM_TENANT_ID`/`ARM_SUBSCRIPTION_ID`, OIDC via `ARM_USE_OIDC`, or Azure CLI via `ARM_USE_CLI`). No new credentials are required.

## Upgrade notes

### Domain-level WAF policies

- Adds the optional `waf_domain_policies` input and the `domain_*` outputs. **No change for existing callers**: when the input is omitted the plan is identical.
### Profile-level WAF security policy replaces endpoint-scoped policies (release 2)

- **Replaces** the endpoint-scoped `azurerm_cdn_frontdoor_security_policy.this[*]` with the single profile-level `azapi_resource.waf_profile_security_policy`. Expect `1 to add, 0 to change, N to destroy` (N = number of shared endpoints) when upgrading from a release before v1020085.
- **No downtime.** Front Door keeps serving traffic throughout. While the old policies are deleted and the new one is created and propagated, requests to the endpoints' `*.azurefd.net` hostnames are **not WAF-inspected** for a few minutes. Custom domains were not inspected before this release, so they don't lose anything. Apply live in a quiet period.
- The create retries (every 15–60 s, for up to 30 minutes) on `already attached to AFDX profile` until the old attachment has gone. This message in the provider logs during the upgrade is expected.
- **Consumer action:** add the `azapi` provider (see [Provider requirements](#provider-requirements)). Plan tests that mock providers need `mock_provider "azapi" {}`.

### v1020085 (release 1): do not use

v1020085 added the profile-level policy while keeping the endpoint-scoped ones. Azure rejects that combination (`Web Application Firewall Policy is already attached to AFDX profile`), so applying it to an existing profile fails. Nothing is changed when it fails. Upgrade straight to release 2.

## Support

For questions contact: platform-team@company.com

<!-- Last regenerated: 2026-07-06 -->
<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.0 |
| <a name="requirement_azapi"></a> [azapi](#requirement\_azapi) | >= 2.14.0, < 3.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 3.0, < 5.0 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_azapi"></a> [azapi](#provider\_azapi) | 2.14.0 |
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | 4.81.0 |

## Modules

No modules.

## Resources

| Name | Type |
|------|------|
| [azapi_resource.waf_profile_security_policy](https://registry.terraform.io/providers/Azure/azapi/latest/docs/resources/resource) | resource |
| [azurerm_cdn_frontdoor_endpoint.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/cdn_frontdoor_endpoint) | resource |
| [azurerm_cdn_frontdoor_firewall_policy.domain](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/cdn_frontdoor_firewall_policy) | resource |
| [azurerm_cdn_frontdoor_firewall_policy.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/cdn_frontdoor_firewall_policy) | resource |
| [azurerm_cdn_frontdoor_profile.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/cdn_frontdoor_profile) | resource |
| [azurerm_cdn_frontdoor_secret.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/cdn_frontdoor_secret) | resource |
| [azurerm_cdn_frontdoor_security_policy.domain](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/cdn_frontdoor_security_policy) | resource |
| [azurerm_role_assignment.frontdoor_kv_secrets_user](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/role_assignment) | resource |
| [azurerm_key_vault.frontdoor](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/data-sources/key_vault) | data source |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_front_door_name"></a> [front\_door\_name](#input\_front\_door\_name) | The name of the Front Door profile. | `string` | n/a | yes |
| <a name="input_key_vault_name"></a> [key\_vault\_name](#input\_key\_vault\_name) | (Optional - Deprecated) The name of the Key Vault containing certificates for Front Door secrets. Only required when using customer-managed certificates instead of AFD-managed certificates. Leave null (default) to use AFD-managed certificates. | `string` | `null` | no |
| <a name="input_key_vault_resource_group_name"></a> [key\_vault\_resource\_group\_name](#input\_key\_vault\_resource\_group\_name) | (Optional - Deprecated) The resource group containing the Key Vault. Only required when key\_vault\_name is specified for customer-managed certificates. | `string` | `null` | no |
| <a name="input_resource_group_name"></a> [resource\_group\_name](#input\_resource\_group\_name) | The name of the resource group in which to create the Front Door. | `string` | n/a | yes |
| <a name="input_secrets"></a> [secrets](#input\_secrets) | (Optional - Deprecated) A map of Key Vault certificates to import as Front Door secrets. Only used with customer-managed certificates. Leave empty (default) to use AFD-managed certificates. | <pre>map(object({<br/>    name                     = string<br/>    key_vault_certificate_id = string<br/>  }))</pre> | `{}` | no |
| <a name="input_shared_endpoints"></a> [shared\_endpoints](#input\_shared\_endpoints) | A map of shared endpoints that delivery teams will use. | <pre>map(object({<br/>    name    = string<br/>    enabled = bool<br/>    tags    = optional(map(string), {})<br/>  }))</pre> | n/a | yes |
| <a name="input_sku_name"></a> [sku\_name](#input\_sku\_name) | The SKU name of the Front Door profile. Possible values are Standard\_AzureFrontDoor and Premium\_AzureFrontDoor. | `string` | `"Standard_AzureFrontDoor"` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | A mapping of tags to assign to the resources. | `map(string)` | `{}` | no |
| <a name="input_waf_custom_block_response_body"></a> [waf\_custom\_block\_response\_body](#input\_waf\_custom\_block\_response\_body) | The custom block response body for the WAF policy. | `string` | `null` | no |
| <a name="input_waf_custom_block_response_status_code"></a> [waf\_custom\_block\_response\_status\_code](#input\_waf\_custom\_block\_response\_status\_code) | The custom block response status code for the WAF policy. | `number` | `null` | no |
| <a name="input_waf_custom_rules"></a> [waf\_custom\_rules](#input\_waf\_custom\_rules) | A list of custom rules for the profile-level WAF policy, managed by the platform team. | <pre>list(object({<br/>    name                           = string<br/>    enabled                        = bool<br/>    priority                       = number<br/>    rate_limit_duration_in_minutes = optional(number)<br/>    rate_limit_threshold           = optional(number)<br/>    type                           = string<br/>    action                         = string<br/>    match_conditions = list(object({<br/>      match_variable     = string<br/>      operator           = string<br/>      negation_condition = bool<br/>      match_values       = list(string)<br/>      transforms         = optional(list(string))<br/>    }))<br/>  }))</pre> | `[]` | no |
| <a name="input_waf_domain_policies"></a> [waf\_domain\_policies](#input\_waf\_domain\_policies) | Additional WAF policies attached to specific custom domains, keyed by a lowercase alphanumeric key<br/>(1-20 characters, used in the policy name). Each entry creates a WAF policy named<br/><waf\_policy\_name><key> with exactly the rules given (the module doesn't combine them with the profile<br/>policy's rules) and, when domain\_names is not empty, a domain-scoped security policy named<br/><front\_door\_name>-waf-<key>-policy that attaches it to those domains with "/*".<br/>A domain-level policy replaces the profile-level policy for its domains, so each entry must contain the<br/>complete protection wanted for them. Domains not listed keep the profile-level policy.<br/>- domain\_names: custom domain resource names (not host names or IDs) on this profile. A domain can be<br/>  listed under one entry only, and must exist before it is listed. Leave empty to create the WAF policy<br/>  without attaching it.<br/>- managed\_rules / custom\_rules: same shape as waf\_managed\_rules / waf\_custom\_rules. | <pre>map(object({<br/>    domain_names = optional(list(string), [])<br/>    managed_rules = list(object({<br/>      type    = string<br/>      version = string<br/>      action  = string<br/>      exclusions = optional(list(object({<br/>        match_variable = string<br/>        operator       = string<br/>        selector       = string<br/>      })), [])<br/>      overrides = optional(list(object({<br/>        rule_group_name = string<br/>        rules = list(object({<br/>          rule_id = string<br/>          enabled = bool<br/>          action  = string<br/>          exclusions = optional(list(object({<br/>            match_variable = string<br/>            operator       = string<br/>            selector       = string<br/>          })), [])<br/>        }))<br/>      })), [])<br/>    }))<br/>    custom_rules = optional(list(object({<br/>      name                           = string<br/>      enabled                        = bool<br/>      priority                       = number<br/>      rate_limit_duration_in_minutes = optional(number)<br/>      rate_limit_threshold           = optional(number)<br/>      type                           = string<br/>      action                         = string<br/>      match_conditions = list(object({<br/>        match_variable     = string<br/>        operator           = string<br/>        negation_condition = bool<br/>        match_values       = list(string)<br/>        transforms         = optional(list(string))<br/>      }))<br/>    })), [])<br/>  }))</pre> | `{}` | no |
| <a name="input_waf_managed_rules"></a> [waf\_managed\_rules](#input\_waf\_managed\_rules) | A list of managed rules for the profile-level WAF policy. | <pre>list(object({<br/>    type    = string<br/>    version = string<br/>    action  = string<br/>    exclusions = optional(list(object({<br/>      match_variable = string<br/>      operator       = string<br/>      selector       = string<br/>    })), [])<br/>    overrides = optional(list(object({<br/>      rule_group_name = string<br/>      rules = list(object({<br/>        rule_id = string<br/>        enabled = bool<br/>        action  = string<br/>        exclusions = optional(list(object({<br/>          match_variable = string<br/>          operator       = string<br/>          selector       = string<br/>        })), [])<br/>      }))<br/>    })), [])<br/>  }))</pre> | <pre>[<br/>  {<br/>    "action": "Block",<br/>    "exclusions": [],<br/>    "overrides": [],<br/>    "type": "Microsoft_DefaultRuleSet",<br/>    "version": "2.1"<br/>  },<br/>  {<br/>    "action": "Block",<br/>    "exclusions": [],<br/>    "overrides": [],<br/>    "type": "Microsoft_BotManagerRuleSet",<br/>    "version": "1.0"<br/>  }<br/>]</pre> | no |
| <a name="input_waf_mode"></a> [waf\_mode](#input\_waf\_mode) | The mode of the WAF policy. Possible values are Detection and Prevention. | `string` | `"Prevention"` | no |
| <a name="input_waf_policy_name"></a> [waf\_policy\_name](#input\_waf\_policy\_name) | The name of the WAF policy. | `string` | n/a | yes |
| <a name="input_waf_redirect_url"></a> [waf\_redirect\_url](#input\_waf\_redirect\_url) | The redirect URL for the WAF policy. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_domain_policy_domain_ids"></a> [domain\_policy\_domain\_ids](#output\_domain\_policy\_domain\_ids) | Custom domain IDs attached to each domain-level WAF policy, keyed by waf\_domain\_policies key. |
| <a name="output_domain_security_policy_ids"></a> [domain\_security\_policy\_ids](#output\_domain\_security\_policy\_ids) | Domain-scoped security policy IDs, keyed by waf\_domain\_policies key. Only entries with at least one domain have one. |
| <a name="output_domain_waf_policy_ids"></a> [domain\_waf\_policy\_ids](#output\_domain\_waf\_policy\_ids) | Domain-level WAF policy IDs, keyed by waf\_domain\_policies key. |
| <a name="output_domain_waf_policy_names"></a> [domain\_waf\_policy\_names](#output\_domain\_waf\_policy\_names) | Domain-level WAF policy names, keyed by waf\_domain\_policies key. Use these to query WAF logs by policy. |
| <a name="output_endpoint_host_names"></a> [endpoint\_host\_names](#output\_endpoint\_host\_names) | A map of endpoint host names. |
| <a name="output_endpoint_ids"></a> [endpoint\_ids](#output\_endpoint\_ids) | A map of endpoint IDs. |
| <a name="output_front_door_id"></a> [front\_door\_id](#output\_front\_door\_id) | The ID of the Front Door profile. |
| <a name="output_front_door_name"></a> [front\_door\_name](#output\_front\_door\_name) | The name of the Front Door profile. |
| <a name="output_resource_group_name"></a> [resource\_group\_name](#output\_resource\_group\_name) | The resource group name containing the Front Door. |
| <a name="output_secret_ids"></a> [secret\_ids](#output\_secret\_ids) | (A map of Front Door secret IDs keyed by the secrets map key. Only populated when using customer-managed certificates. Empty when using AFD-managed certificates (default). |
| <a name="output_sku_name"></a> [sku\_name](#output\_sku\_name) | The SKU name of the Front Door profile. |
| <a name="output_waf_policy_id"></a> [waf\_policy\_id](#output\_waf\_policy\_id) | The ID of the WAF policy. |
| <a name="output_waf_security_policy_id"></a> [waf\_security\_policy\_id](#output\_waf\_security\_policy\_id) | The ID of the profile-level WAF security policy that applies the shared WAF policy to every domain on the profile. |
<!-- END_TF_DOCS -->
