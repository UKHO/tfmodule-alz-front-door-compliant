# Layer 1: plan-only tests for the profile-level WAF security policy (PBI #325707).
# No Azure credentials required — both providers are mocked. Profile and WAF policy IDs
# are overridden at plan time so the security policy's references can be asserted.

mock_provider "azurerm" {}
mock_provider "azapi" {}

override_resource {
  target          = azurerm_cdn_frontdoor_profile.this
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-frontdoor-plantest/providers/Microsoft.Cdn/profiles/fdplantest"
  }
}

override_resource {
  target          = azurerm_cdn_frontdoor_firewall_policy.this
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-frontdoor-plantest/providers/Microsoft.Network/frontDoorWebApplicationFirewallPolicies/wafplantest"
  }
}

variables {
  resource_group_name = "rg-frontdoor-plantest"
  front_door_name     = "fdplantest"
  sku_name            = "Premium_AzureFrontDoor"
  waf_policy_name     = "wafplantest"
  waf_mode            = "Prevention"

  shared_endpoints = {
    default = {
      name    = "ep-plantest"
      enabled = true
    }
  }

  tags = {
    environment = "test"
  }
}

run "profile_level_policy_attaches_shared_waf_to_profile" {
  command = plan

  assert {
    condition     = azapi_resource.waf_profile_security_policy.type == "Microsoft.Cdn/profiles/securityPolicies@2026-07-01"
    error_message = "Profile-level security policy must use Microsoft.Cdn/profiles/securityPolicies@2026-07-01."
  }

  assert {
    condition     = azapi_resource.waf_profile_security_policy.name == "fdplantest-waf-profile-policy"
    error_message = "Profile-level security policy name must be '<front_door_name>-waf-profile-policy'."
  }

  assert {
    condition     = azapi_resource.waf_profile_security_policy.parent_id == azurerm_cdn_frontdoor_profile.this.id
    error_message = "Profile-level security policy must be a child of the module's Front Door profile."
  }

  assert {
    condition     = azapi_resource.waf_profile_security_policy.body.properties.parameters.isProfileLevel == true
    error_message = "Security policy must be profile-level (isProfileLevel = true)."
  }

  assert {
    condition     = azapi_resource.waf_profile_security_policy.body.properties.parameters.type == "WebApplicationFirewall"
    error_message = "Security policy type must be WebApplicationFirewall."
  }

  assert {
    condition     = azapi_resource.waf_profile_security_policy.body.properties.parameters.wafPolicy.id == azurerm_cdn_frontdoor_firewall_policy.this.id
    error_message = "Profile-level security policy must reference the shared WAF policy."
  }

  # Release 1 keeps the endpoint-scoped policies so there is no coverage gap during rollout.
  assert {
    condition     = length(azurerm_cdn_frontdoor_security_policy.this) == length(var.shared_endpoints)
    error_message = "Endpoint-scoped security policies must remain (one per shared endpoint) until the follow-up release."
  }
}

run "single_profile_level_policy_with_multiple_endpoints" {
  command = plan

  variables {
    shared_endpoints = {
      one = {
        name    = "ep-plantest-one"
        enabled = true
      }
      two = {
        name    = "ep-plantest-two"
        enabled = true
      }
    }
  }

  assert {
    condition     = azapi_resource.waf_profile_security_policy.body.properties.parameters.isProfileLevel == true
    error_message = "Exactly one profile-level security policy must be planned regardless of endpoint count."
  }

  assert {
    condition     = length(azurerm_cdn_frontdoor_security_policy.this) == 2
    error_message = "Expected one endpoint-scoped security policy per shared endpoint."
  }
}

run "profile_level_policy_created_with_no_endpoints" {
  command = plan

  variables {
    shared_endpoints = {}
  }

  assert {
    condition     = azapi_resource.waf_profile_security_policy.body.properties.parameters.isProfileLevel == true
    error_message = "Profile-level security policy must be created even when there are no shared endpoints."
  }

  assert {
    condition     = length(azurerm_cdn_frontdoor_security_policy.this) == 0
    error_message = "No endpoint-scoped security policies expected when there are no shared endpoints."
  }
}
