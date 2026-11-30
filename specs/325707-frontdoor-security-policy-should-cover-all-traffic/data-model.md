# Data Model: Profile-level WAF coverage

**Feature**: `325707-frontdoor-security-policy-should-cover-all-traffic` | **Date**: 2026-11-30

## Entities (module `front-door-platform`)

### Front Door profile — `azurerm_cdn_frontdoor_profile.this` (unchanged)
- Azure type: `Microsoft.Cdn/profiles`, SKU `Premium_AzureFrontDoor`
- Parent of: endpoints, WAF security policies, and delivery-team custom domains/routes (in other states)

### Shared WAF policy — `azurerm_cdn_frontdoor_firewall_policy.this` (unchanged)
- Azure type: `Microsoft.Network/FrontDoorWebApplicationFirewallPolicies`
- Key attributes: `mode` (consumer-validated), `managed_rule[*]`, `custom_rule[*]`, `request_body_check_enabled = true`
- Referenced by: endpoint-scoped security policies (until release 2) and the profile-level security policy

### Profile-level security policy — `azapi_resource.waf_profile_security_policy` (**new, release 1**)

| Field | Value | Rule |
|---|---|---|
| `type` | `Microsoft.Cdn/profiles/securityPolicies@2026-07-01` | Fixed. Asserted by compliance and plan tests |
| `name` | `"${var.front_door_name}-waf-profile-policy"` | Derived. No input |
| `parent_id` | `azurerm_cdn_frontdoor_profile.this.id` | Must be the module's profile |
| `body.properties.parameters.type` | `WebApplicationFirewall` | Required by API |
| `body.properties.parameters.isProfileLevel` | `true` | Always true. No toggle (FR-010) |
| `body.properties.parameters.wafPolicy.id` | `azurerm_cdn_frontdoor_firewall_policy.this.id` | Must be the shared WAF policy |
| `body.properties.parameters.associations` | *(omitted)* | Optional for profile-level policies |

- Cardinality: exactly **1** per module instance, whatever the number of `shared_endpoints` (including 0)
- Coverage: every domain on the profile, including `*.azurefd.net` endpoint domains and custom domains created later by `front-door-delivery`

### Endpoint-scoped security policy — `azurerm_cdn_frontdoor_security_policy.this[<endpoint key>]` (existing; **removed in release 2**)
- Azure type: `Microsoft.Cdn/profiles/securityPolicies` (domain associations, `patterns_to_match = ["/*"]`)
- Name: `"<endpoint name>-security-policy"`. Cardinality: one per `var.shared_endpoints` entry
- Covers only that endpoint's `azurefd.net` domain

## State transitions (per consumer environment)

```text
           (current, ≤ v962086)               (release 1 applied)                  (release 2 applied)
┌──────────────────────────────┐   apply    ┌──────────────────────────────┐   apply   ┌──────────────────────────────┐
│ endpoint policy × N           │ ───────▶  │ endpoint policy × N          │ ───────▶ │ profile-level policy × 1     │
│ custom domains: NOT covered   │  +1 only  │ profile-level policy × 1     │  −N only │ all domains covered          │
└──────────────────────────────┘            │ all domains covered          │          └──────────────────────────────┘
                                            └──────────────────────────────┘
```

- Release 1 apply: **adds 1** security policy and destroys nothing.
- Release 2 apply (from release 1 state): **destroys N** endpoint-scoped policies, and the profile-level policy is unchanged.
- Forbidden transition: current → release 2 directly. It would create and destroy concurrently, causing a gap (see research R3).

## Precedence (Azure behaviour)

route-level > domain-level > profile-level. While both exist (between releases 1 and 2), the `azurefd.net` domains are evaluated by their domain-level policy. Both reference the same WAF policy, so the result is identical.
