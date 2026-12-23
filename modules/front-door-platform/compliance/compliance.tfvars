# Variable values for terraform-compliance plan generation.
# These are test values only — this file is used to generate a plan JSON for
# terraform-compliance BDD checks. No resources are deployed.
# subscription_id is supplied at runtime by Invoke-TfCompliance.ps1 via -var flag.

resource_group_name = "rg-frontdoor-platform-compliance"
front_door_name     = "fdplatformcompliancetest"
sku_name            = "Premium_AzureFrontDoor"

waf_policy_name = "wafplatformcompliancetest"
waf_mode        = "Prevention"

shared_endpoints = {
  default = {
    name    = "ep-compliancetest"
    enabled = true
  }
}

# Domain-level WAF policies: every generated WAF policy must pass the same guardrails as the profile
# policy. One is attached to a (fictitious) custom domain, one is not attached.
waf_domain_policies = {
  svca = {
    domain_names = ["svca-compliance-domain"]
    managed_rules = [
      {
        type      = "Microsoft_DefaultRuleSet"
        version   = "2.2"
        action    = "Block"
        overrides = [{ rule_group_name = "PROTOCOL-ATTACK", rules = [{ rule_id = "921120", enabled = false, action = "AnomalyScoring" }] }]
      },
      { type = "Microsoft_BotManagerRuleSet", version = "1.1", action = "Block" },
    ]
    custom_rules = [
      {
        name                           = "RateLimitPerIP"
        enabled                        = true
        priority                       = 100
        type                           = "RateLimitRule"
        action                         = "Block"
        rate_limit_duration_in_minutes = 1
        rate_limit_threshold           = 1000
        match_conditions = [
          { match_variable = "RequestUri", operator = "Contains", negation_condition = false, match_values = ["/"] },
        ]
      },
    ]
  }
  svcb = {
    managed_rules = [
      { type = "Microsoft_DefaultRuleSet", version = "2.2", action = "Block" },
      { type = "Microsoft_BotManagerRuleSet", version = "1.1", action = "Block" },
    ]
  }
}
tags = {
  environment   = "test"
  "managed-by"  = "platform"
  "cost-centre" = "0000"
}
