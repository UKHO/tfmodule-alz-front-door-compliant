# Layer 1: plan-only tests for WAF managed rule overrides. No Azure credentials required.

mock_provider "azurerm" {}
mock_provider "azapi" {}

variables {
  resource_group_name = "rg-frontdoor-plantest"
  front_door_name     = "fdplantest"
  sku_name            = "Premium_AzureFrontDoor"
  waf_policy_name     = "wafplantest"
  waf_mode            = "Prevention"
  shared_endpoints    = {}

  tags = {
    environment = "test"
  }
}

run "rule_override_exclusions_are_scoped_to_the_rule" {
  command = plan

  variables {
    waf_managed_rules = [
      {
        type    = "Microsoft_DefaultRuleSet"
        version = "2.2"
        action  = "Block"
        overrides = [
          {
            rule_group_name = "PHP"
            rules = [
              {
                rule_id = "933110"
                enabled = true
                action  = "AnomalyScoring"
                exclusions = [
                  { match_variable = "RequestBodyJsonArgNames", operator = "Equals", selector = "comment" }
                ]
              },
              { rule_id = "933100", enabled = true, action = "AnomalyScoring" },
            ]
          }
        ]
      }
    ]
  }

  assert {
    condition = (
      length(azurerm_cdn_frontdoor_firewall_policy.this.managed_rule[0].exclusion) == 0 &&
      length(azurerm_cdn_frontdoor_firewall_policy.this.managed_rule[0].override[0].rule[0].exclusion) == 1 &&
      azurerm_cdn_frontdoor_firewall_policy.this.managed_rule[0].override[0].rule[0].exclusion[0].match_variable == "RequestBodyJsonArgNames" &&
      azurerm_cdn_frontdoor_firewall_policy.this.managed_rule[0].override[0].rule[0].exclusion[0].operator == "Equals" &&
      azurerm_cdn_frontdoor_firewall_policy.this.managed_rule[0].override[0].rule[0].exclusion[0].selector == "comment"
    )
    error_message = "Rule override exclusions must render on the overridden rule only, not on the rule set."
  }

  assert {
    condition     = length(azurerm_cdn_frontdoor_firewall_policy.this.managed_rule[0].override[0].rule[1].exclusion) == 0
    error_message = "A rule override without exclusions must not render any exclusion blocks."
  }
}
