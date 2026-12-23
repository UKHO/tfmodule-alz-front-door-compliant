# Layer 1: plan-only tests for domain-level WAF policies (waf_domain_policies) and their
# domain-scoped security policies. No Azure credentials required. The profile ID is overridden so
# custom domain IDs built from it can be asserted.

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

override_resource {
  target          = azurerm_cdn_frontdoor_firewall_policy.domain
  override_during = plan
  values = {
    id = "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-frontdoor-plantest/providers/Microsoft.Network/frontDoorWebApplicationFirewallPolicies/wafplantestdomain"
  }
}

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

  waf_domain_policies = {
    svca = {
      domain_names = ["svca-one-domain", "svca-two-domain"]
      managed_rules = [
        {
          type       = "Microsoft_DefaultRuleSet"
          version    = "2.2"
          action     = "Block"
          exclusions = [{ match_variable = "RequestHeaderNames", operator = "Equals", selector = "x-svca" }]
          overrides = [
            {
              rule_group_name = "SQLI"
              rules = [
                {
                  rule_id    = "942200"
                  enabled    = true
                  action     = "AnomalyScoring"
                  exclusions = [{ match_variable = "RequestBodyJsonArgNames", operator = "Equals", selector = "comment" }]
                },
              ]
            },
          ]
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
        {
          name     = "AllowSvcaUploads"
          enabled  = true
          priority = 200
          type     = "MatchRule"
          action   = "Allow"
          match_conditions = [
            { match_variable = "RequestMethod", operator = "Equal", negation_condition = false, match_values = ["POST"] },
          ]
        },
      ]
    }
    svcb = {
      domain_names = ["svcb-domain"]
      managed_rules = [
        { type = "Microsoft_DefaultRuleSet", version = "2.2", action = "Block" },
      ]
    }
    svcc = {
      managed_rules = [
        { type = "Microsoft_DefaultRuleSet", version = "2.2", action = "Block" },
      ]
    }
  }
}

run "defaults_create_no_domain_resources" {
  command = plan

  variables {
    waf_domain_policies = {}
  }

  assert {
    condition = (
      length(azurerm_cdn_frontdoor_firewall_policy.domain) == 0 &&
      length(azurerm_cdn_frontdoor_security_policy.domain) == 0
    )
    error_message = "No domain WAF or security policies may be planned when waf_domain_policies is omitted."
  }

  assert {
    condition = (
      length(azurerm_cdn_frontdoor_firewall_policy.this.managed_rule) == 2 &&
      azurerm_cdn_frontdoor_firewall_policy.this.managed_rule[0].type == "Microsoft_DefaultRuleSet" &&
      azurerm_cdn_frontdoor_firewall_policy.this.managed_rule[0].version == "2.1" &&
      azurerm_cdn_frontdoor_firewall_policy.this.managed_rule[1].type == "Microsoft_BotManagerRuleSet"
    )
    error_message = "The profile policy must keep rendering waf_managed_rules (module defaults)."
  }

  assert {
    condition = (
      azapi_resource.waf_profile_security_policy.name == "fdplantest-waf-profile-policy" &&
      azapi_resource.waf_profile_security_policy.body.properties.parameters.isProfileLevel == true &&
      azapi_resource.waf_profile_security_policy.body.properties.parameters.wafPolicy.id == azurerm_cdn_frontdoor_firewall_policy.this.id
    )
    error_message = "The profile-level security policy must be unchanged when waf_domain_policies is omitted."
  }

  assert {
    condition = (
      length(output.domain_waf_policy_names) == 0 &&
      length(output.domain_waf_policy_ids) == 0 &&
      length(output.domain_security_policy_ids) == 0 &&
      length(output.domain_policy_domain_ids) == 0
    )
    error_message = "Domain policy outputs must be empty when waf_domain_policies is omitted."
  }
}

run "domain_policy_renders_rules_as_given" {
  command = plan

  variables {
    waf_redirect_url                      = "https://example.com/blocked"
    waf_custom_block_response_status_code = 403
  }

  assert {
    condition = (
      azurerm_cdn_frontdoor_firewall_policy.domain["svca"].name == "wafplantestsvca" &&
      azurerm_cdn_frontdoor_firewall_policy.domain["svca"].mode == "Prevention" &&
      azurerm_cdn_frontdoor_firewall_policy.domain["svca"].enabled == true &&
      azurerm_cdn_frontdoor_firewall_policy.domain["svca"].request_body_check_enabled == true &&
      azurerm_cdn_frontdoor_firewall_policy.domain["svca"].redirect_url == "https://example.com/blocked" &&
      azurerm_cdn_frontdoor_firewall_policy.domain["svca"].custom_block_response_status_code == 403 &&
      azurerm_cdn_frontdoor_firewall_policy.domain["svca"].sku_name == "Premium_AzureFrontDoor"
    )
    error_message = "Domain policies must be named <waf_policy_name><key> and share the profile policy's mode, request body inspection, block/redirect settings and SKU."
  }

  assert {
    condition = (
      length(azurerm_cdn_frontdoor_firewall_policy.domain["svca"].managed_rule) == 2 &&
      azurerm_cdn_frontdoor_firewall_policy.domain["svca"].managed_rule[0].version == "2.2" &&
      azurerm_cdn_frontdoor_firewall_policy.domain["svca"].managed_rule[0].exclusion[0].selector == "x-svca" &&
      azurerm_cdn_frontdoor_firewall_policy.domain["svca"].managed_rule[0].override[0].rule[0].rule_id == "942200" &&
      azurerm_cdn_frontdoor_firewall_policy.domain["svca"].managed_rule[0].override[0].rule[0].exclusion[0].selector == "comment" &&
      jsonencode(azurerm_cdn_frontdoor_firewall_policy.domain["svca"].custom_rule[*].name) == jsonencode(["RateLimitPerIP", "AllowSvcaUploads"])
    )
    error_message = "A domain policy must render exactly the managed and custom rules given for it."
  }

  assert {
    condition = (
      length(azurerm_cdn_frontdoor_firewall_policy.domain["svcb"].managed_rule) == 1 &&
      length(azurerm_cdn_frontdoor_firewall_policy.domain["svcb"].custom_rule) == 0 &&
      length(azurerm_cdn_frontdoor_firewall_policy.this.custom_rule) == 0 &&
      length(azurerm_cdn_frontdoor_firewall_policy.this.managed_rule[0].exclusion) == 0
    )
    error_message = "A domain policy's rules must not reach other domain policies or the profile policy."
  }
}

run "association_per_policy_with_custom_domain_ids" {
  command = plan

  assert {
    condition     = length(azurerm_cdn_frontdoor_security_policy.domain) == 2
    error_message = "Each domain policy with domains must get exactly one security policy."
  }

  assert {
    condition = (
      azurerm_cdn_frontdoor_security_policy.domain["svca"].name == "fdplantest-waf-svca-policy" &&
      azurerm_cdn_frontdoor_security_policy.domain["svca"].cdn_frontdoor_profile_id == azurerm_cdn_frontdoor_profile.this.id &&
      azurerm_cdn_frontdoor_security_policy.domain["svca"].security_policies[0].firewall[0].cdn_frontdoor_firewall_policy_id == azurerm_cdn_frontdoor_firewall_policy.domain["svca"].id
    )
    error_message = "A domain security policy must be named <front_door_name>-waf-<key>-policy and reference its own WAF policy on this profile."
  }

  assert {
    condition = (
      jsonencode(azurerm_cdn_frontdoor_security_policy.domain["svca"].security_policies[0].firewall[0].association[0].domain[*].cdn_frontdoor_domain_id) == jsonencode([
        "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-frontdoor-plantest/providers/Microsoft.Cdn/profiles/fdplantest/customDomains/svca-one-domain",
        "/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-frontdoor-plantest/providers/Microsoft.Cdn/profiles/fdplantest/customDomains/svca-two-domain",
      ])
    )
    error_message = "Associations must be the listed custom domains on this profile, in order."
  }

  assert {
    condition = alltrue([
      for key, policy in azurerm_cdn_frontdoor_security_policy.domain :
      jsonencode(policy.security_policies[0].firewall[0].association[0].patterns_to_match) == jsonencode(["/*"]) &&
      alltrue([
        for domain in policy.security_policies[0].firewall[0].association[0].domain :
        strcontains(domain.cdn_frontdoor_domain_id, "/customDomains/") && !strcontains(domain.cdn_frontdoor_domain_id, "/afdEndpoints/")
      ])
    ])
    error_message = "Associations must be domain-scoped (custom domains, \"/*\") and never endpoint-scoped."
  }
}

run "policy_without_domains_has_no_association" {
  command = plan

  assert {
    condition = (
      contains(keys(azurerm_cdn_frontdoor_firewall_policy.domain), "svcc") &&
      !contains(keys(azurerm_cdn_frontdoor_security_policy.domain), "svcc")
    )
    error_message = "An entry without domains must get its WAF policy but no security policy."
  }
}

run "profile_association_untouched_with_domain_policies" {
  command = plan

  assert {
    condition = (
      azapi_resource.waf_profile_security_policy.name == "fdplantest-waf-profile-policy" &&
      azapi_resource.waf_profile_security_policy.body.properties.parameters.isProfileLevel == true &&
      azapi_resource.waf_profile_security_policy.body.properties.parameters.wafPolicy.id == azurerm_cdn_frontdoor_firewall_policy.this.id &&
      azurerm_cdn_frontdoor_firewall_policy.this.managed_rule[0].version == "2.1"
    )
    error_message = "Domain policies must not change the profile-level policy or its association."
  }
}

run "outputs_expose_domain_policies" {
  command = plan

  assert {
    condition = (
      output.domain_waf_policy_names == { svca = "wafplantestsvca", svcb = "wafplantestsvcb", svcc = "wafplantestsvcc" } &&
      keys(output.domain_waf_policy_ids) == ["svca", "svcb", "svcc"] &&
      keys(output.domain_security_policy_ids) == ["svca", "svcb"] &&
      length(output.domain_policy_domain_ids["svcc"]) == 0
    )
    error_message = "Domain policy outputs must be keyed by entry, with security policy IDs only for entries with domains."
  }
}

run "profile_and_domain_rendering_equivalent" {
  command = plan

  variables {
    waf_managed_rules = [
      {
        type       = "Microsoft_DefaultRuleSet"
        version    = "2.2"
        action     = "Block"
        exclusions = [{ match_variable = "RequestHeaderNames", operator = "Equals", selector = "x-svca" }]
        overrides = [
          {
            rule_group_name = "SQLI"
            rules = [
              {
                rule_id    = "942200"
                enabled    = true
                action     = "AnomalyScoring"
                exclusions = [{ match_variable = "RequestBodyJsonArgNames", operator = "Equals", selector = "comment" }]
              },
            ]
          },
        ]
      },
      { type = "Microsoft_BotManagerRuleSet", version = "1.1", action = "Block" },
    ]
    waf_custom_rules = [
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
      {
        name     = "AllowSvcaUploads"
        enabled  = true
        priority = 200
        type     = "MatchRule"
        action   = "Allow"
        match_conditions = [
          { match_variable = "RequestMethod", operator = "Equal", negation_condition = false, match_values = ["POST"] },
        ]
      },
    ]
  }

  assert {
    condition = (
      jsonencode(azurerm_cdn_frontdoor_firewall_policy.this.managed_rule) == jsonencode(azurerm_cdn_frontdoor_firewall_policy.domain["svca"].managed_rule) &&
      jsonencode(azurerm_cdn_frontdoor_firewall_policy.this.custom_rule) == jsonencode(azurerm_cdn_frontdoor_firewall_policy.domain["svca"].custom_rule)
    )
    error_message = "The profile policy and a domain policy given the same rules must render identically."
  }
}

# ─── Validation failures ─────────────────────────────────────────────────────

run "duplicate_domain_ownership_rejected" {
  command = plan

  variables {
    waf_domain_policies = {
      svca = { domain_names = ["shared-domain"], managed_rules = [{ type = "Microsoft_DefaultRuleSet", version = "2.2", action = "Block" }] }
      svcb = { domain_names = ["shared-domain"], managed_rules = [{ type = "Microsoft_DefaultRuleSet", version = "2.2", action = "Block" }] }
    }
  }

  expect_failures = [var.waf_domain_policies]
}

run "duplicate_domain_differing_only_in_case_rejected" {
  command = plan

  variables {
    waf_domain_policies = {
      svca = { domain_names = ["shared-domain"], managed_rules = [{ type = "Microsoft_DefaultRuleSet", version = "2.2", action = "Block" }] }
      svcb = { domain_names = ["Shared-Domain"], managed_rules = [{ type = "Microsoft_DefaultRuleSet", version = "2.2", action = "Block" }] }
    }
  }

  expect_failures = [var.waf_domain_policies]
}

run "reserved_profile_key_rejected" {
  command = plan

  variables {
    waf_domain_policies = {
      profile = { domain_names = ["svca-domain"], managed_rules = [{ type = "Microsoft_DefaultRuleSet", version = "2.2", action = "Block" }] }
    }
  }

  expect_failures = [var.waf_domain_policies]
}

run "endpoint_id_as_domain_rejected" {
  command = plan

  variables {
    waf_domain_policies = {
      svca = {
        domain_names  = ["/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg/providers/Microsoft.Cdn/profiles/fdplantest/afdEndpoints/ep"]
        managed_rules = [{ type = "Microsoft_DefaultRuleSet", version = "2.2", action = "Block" }]
      }
    }
  }

  expect_failures = [var.waf_domain_policies]
}

run "host_name_as_domain_rejected" {
  command = plan

  variables {
    waf_domain_policies = {
      svca = { domain_names = ["www.example.com"], managed_rules = [{ type = "Microsoft_DefaultRuleSet", version = "2.2", action = "Block" }] }
    }
  }

  expect_failures = [var.waf_domain_policies]
}

run "too_many_domains_rejected" {
  command = plan

  variables {
    waf_domain_policies = {
      svca = {
        domain_names  = [for i in range(226) : "svca-domain-${i}"]
        managed_rules = [{ type = "Microsoft_DefaultRuleSet", version = "2.2", action = "Block" }]
      }
    }
  }

  expect_failures = [var.waf_domain_policies]
}

run "invalid_key_rejected" {
  command = plan

  variables {
    waf_domain_policies = {
      "Svc-A" = { managed_rules = [{ type = "Microsoft_DefaultRuleSet", version = "2.2", action = "Block" }] }
    }
  }

  expect_failures = [var.waf_domain_policies]
}

run "policy_without_managed_rules_rejected" {
  command = plan

  variables {
    waf_domain_policies = {
      svca = { managed_rules = [] }
    }
  }

  expect_failures = [var.waf_domain_policies]
}

run "duplicate_custom_rule_name_rejected" {
  command = plan

  variables {
    waf_domain_policies = {
      svca = {
        managed_rules = [{ type = "Microsoft_DefaultRuleSet", version = "2.2", action = "Block" }]
        custom_rules = [
          for priority in [100, 200] : {
            name     = "SameName"
            enabled  = true
            priority = priority
            type     = "MatchRule"
            action   = "Allow"
            match_conditions = [
              { match_variable = "RequestMethod", operator = "Equal", negation_condition = false, match_values = ["GET"] },
            ]
          }
        ]
      }
    }
  }

  expect_failures = [azurerm_cdn_frontdoor_firewall_policy.domain]
}

run "duplicate_custom_rule_priority_rejected" {
  command = plan

  variables {
    waf_domain_policies = {
      svca = {
        managed_rules = [{ type = "Microsoft_DefaultRuleSet", version = "2.2", action = "Block" }]
        custom_rules = [
          for name in ["RuleOne", "RuleTwo"] : {
            name     = name
            enabled  = true
            priority = 100
            type     = "MatchRule"
            action   = "Allow"
            match_conditions = [
              { match_variable = "RequestMethod", operator = "Equal", negation_condition = false, match_values = ["GET"] },
            ]
          }
        ]
      }
    }
  }

  expect_failures = [azurerm_cdn_frontdoor_firewall_policy.domain]
}

run "too_many_regex_rules_rejected" {
  command = plan

  variables {
    waf_domain_policies = {
      svca = {
        managed_rules = [{ type = "Microsoft_DefaultRuleSet", version = "2.2", action = "Block" }]
        custom_rules = [
          for i in range(6) : {
            name     = "RegexRule${i}"
            enabled  = true
            priority = 200 + i
            type     = "MatchRule"
            action   = "Allow"
            match_conditions = [
              { match_variable = "RequestUri", operator = "RegEx", negation_condition = false, match_values = ["^/path${i}$"] },
            ]
          }
        ]
      }
    }
  }

  expect_failures = [azurerm_cdn_frontdoor_firewall_policy.this]
}

run "too_many_exclusions_rejected" {
  command = plan

  # 110 in total (rule set + rule), but no single list over 100, so only the combined-limit
  # precondition can catch it.
  variables {
    waf_domain_policies = {
      svca = {
        managed_rules = [
          {
            type    = "Microsoft_DefaultRuleSet"
            version = "2.2"
            action  = "Block"
            exclusions = [
              for i in range(60) : { match_variable = "RequestBodyJsonArgNames", operator = "Equals", selector = "field${i}" }
            ]
            overrides = [
              {
                rule_group_name = "SQLI"
                rules = [
                  {
                    rule_id = "942200"
                    enabled = true
                    action  = "AnomalyScoring"
                    exclusions = [
                      for i in range(50) : { match_variable = "QueryStringArgNames", operator = "Equals", selector = "arg${i}" }
                    ]
                  },
                ]
              },
            ]
          },
        ]
      }
    }
  }

  expect_failures = [azurerm_cdn_frontdoor_firewall_policy.this]
}
