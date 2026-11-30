# Contract: `front-door-platform` module interface changes

**Feature**: `325707-frontdoor-security-policy-should-cover-all-traffic` | **Date**: 2026-11-30

## Release 1

### Provider requirements (consumer-visible, additive)

```hcl
terraform {
  required_providers {
    azurerm = { source = "hashicorp/azurerm", version = ">= 3.0, < 5.0" } # unchanged
    azapi   = { source = "Azure/azapi",       version = ">= 2.14.0, < 3.0.0" } # NEW
  }
}
```

Consumers **should** declare `azapi` in their root `required_providers` and add `provider "azapi" {}`. azapi reads the same `ARM_CLIENT_ID` / `ARM_CLIENT_SECRET` / `ARM_TENANT_ID` / `ARM_SUBSCRIPTION_ID`, OIDC (`ARM_USE_OIDC`) and CLI (`ARM_USE_CLI`) settings as azurerm, so no new credentials are needed. Plan tests that mock providers need `mock_provider "azapi" {}`.

### Inputs

No changes. No new inputs, no new defaults, no removed inputs.

### Outputs

| Output | Type | Description | Status |
|---|---|---|---|
| `waf_security_policy_id` | `string` | Resource ID of the profile-level WAF security policy (`Microsoft.Cdn/profiles/securityPolicies`) | **New** |
| all existing outputs | — | — | Unchanged |

### Resource addresses

| Address | Change |
|---|---|
| `azapi_resource.waf_profile_security_policy` | **Added** |
| `azurerm_cdn_frontdoor_security_policy.this[*]` | Unchanged |

**Consumer plan expectation (upgrading from any earlier release)**: `1 to add, 0 to change, 0 to destroy` for module resources (other unrelated drift aside).

## Release 2

### Provider requirements, inputs, outputs

Same as release 1.

### Resource addresses

| Address | Change |
|---|---|
| `azurerm_cdn_frontdoor_security_policy.this[*]` | **Removed** (destroyed on apply) |
| `azapi_resource.waf_profile_security_policy` | Unchanged |

**Consumer plan expectation (upgrading from release 1 state)**: `0 to add, 0 to change, N to destroy`, where N is the number of `shared_endpoints`, and all destroys are `azurerm_cdn_frontdoor_security_policy.this[...]`.

**Precondition**: release 1 MUST already be applied in the environment. Going straight from an earlier release to release 2 causes a WAF coverage gap.
