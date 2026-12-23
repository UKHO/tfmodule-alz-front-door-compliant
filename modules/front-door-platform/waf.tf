resource "azurerm_cdn_frontdoor_firewall_policy" "this" {
  name                              = var.waf_policy_name
  resource_group_name               = var.resource_group_name
  sku_name                          = azurerm_cdn_frontdoor_profile.this.sku_name
  enabled                           = true
  mode                              = var.waf_mode
  redirect_url                      = var.waf_redirect_url
  custom_block_response_status_code = var.waf_custom_block_response_status_code
  custom_block_response_body        = var.waf_custom_block_response_body
  request_body_check_enabled        = true

  dynamic "custom_rule" {
    for_each = var.waf_custom_rules
    content {
      name                           = custom_rule.value.name
      enabled                        = custom_rule.value.enabled
      priority                       = custom_rule.value.priority
      rate_limit_duration_in_minutes = custom_rule.value.rate_limit_duration_in_minutes
      rate_limit_threshold           = custom_rule.value.rate_limit_threshold
      type                           = custom_rule.value.type
      action                         = custom_rule.value.action

      dynamic "match_condition" {
        for_each = custom_rule.value.match_conditions
        content {
          match_variable     = match_condition.value.match_variable
          operator           = match_condition.value.operator
          negation_condition = match_condition.value.negation_condition
          match_values       = match_condition.value.match_values
          transforms         = match_condition.value.transforms
        }
      }
    }
  }

  dynamic "managed_rule" {
    for_each = var.waf_managed_rules
    content {
      type    = managed_rule.value.type
      version = managed_rule.value.version
      action  = managed_rule.value.action

      dynamic "exclusion" {
        for_each = managed_rule.value.exclusions
        content {
          match_variable = exclusion.value.match_variable
          operator       = exclusion.value.operator
          selector       = exclusion.value.selector
        }
      }

      dynamic "override" {
        for_each = managed_rule.value.overrides
        content {
          rule_group_name = override.value.rule_group_name

          dynamic "rule" {
            for_each = override.value.rules
            content {
              rule_id = rule.value.rule_id
              enabled = rule.value.enabled
              action  = rule.value.action

              # Rule-scoped exclusions: only this rule skips the selected request element.
              dynamic "exclusion" {
                for_each = rule.value.exclusions
                content {
                  match_variable = exclusion.value.match_variable
                  operator       = exclusion.value.operator
                  selector       = exclusion.value.selector
                }
              }
            }
          }
        }
      }
    }
  }

  tags = var.tags

  # Azure limits checked at plan time for the profile policy and every domain policy. They live on this
  # always-present resource so callers who don't use domain policies get no extra resources in their plans.
  lifecycle {
    precondition {
      condition     = length(local.waf_attached_domain_policies) + 1 <= 200
      error_message = "At most 200 security policies are allowed per Front Door profile (the profile-level policy plus one per domain policy with domains)."
    }

    precondition {
      condition     = length(local.waf_policies_over_limits) == 0
      error_message = "WAF policy limits exceeded (max 100 managed rule exclusions, 100 custom rules and 5 RegEx custom rules per policy) for: ${join(", ", local.waf_policies_over_limits)}."
    }
  }
}

# One WAF policy per waf_domain_policies entry, with exactly the rules given. Created even when the entry has
# no domains yet, so attaching a domain later only adds the association.
resource "azurerm_cdn_frontdoor_firewall_policy" "domain" {
  for_each = var.waf_domain_policies

  name                              = local.waf_domain_policy_names[each.key]
  resource_group_name               = var.resource_group_name
  sku_name                          = azurerm_cdn_frontdoor_profile.this.sku_name
  enabled                           = true
  mode                              = var.waf_mode
  redirect_url                      = var.waf_redirect_url
  custom_block_response_status_code = var.waf_custom_block_response_status_code
  custom_block_response_body        = var.waf_custom_block_response_body
  request_body_check_enabled        = true

  dynamic "custom_rule" {
    for_each = each.value.custom_rules
    content {
      name                           = custom_rule.value.name
      enabled                        = custom_rule.value.enabled
      priority                       = custom_rule.value.priority
      rate_limit_duration_in_minutes = custom_rule.value.rate_limit_duration_in_minutes
      rate_limit_threshold           = custom_rule.value.rate_limit_threshold
      type                           = custom_rule.value.type
      action                         = custom_rule.value.action

      dynamic "match_condition" {
        for_each = custom_rule.value.match_conditions
        content {
          match_variable     = match_condition.value.match_variable
          operator           = match_condition.value.operator
          negation_condition = match_condition.value.negation_condition
          match_values       = match_condition.value.match_values
          transforms         = match_condition.value.transforms
        }
      }
    }
  }

  dynamic "managed_rule" {
    for_each = each.value.managed_rules
    content {
      type    = managed_rule.value.type
      version = managed_rule.value.version
      action  = managed_rule.value.action

      dynamic "exclusion" {
        for_each = managed_rule.value.exclusions
        content {
          match_variable = exclusion.value.match_variable
          operator       = exclusion.value.operator
          selector       = exclusion.value.selector
        }
      }

      dynamic "override" {
        for_each = managed_rule.value.overrides
        content {
          rule_group_name = override.value.rule_group_name

          dynamic "rule" {
            for_each = override.value.rules
            content {
              rule_id = rule.value.rule_id
              enabled = rule.value.enabled
              action  = rule.value.action

              # Rule-scoped exclusions: only this rule skips the selected request element.
              dynamic "exclusion" {
                for_each = rule.value.exclusions
                content {
                  match_variable = exclusion.value.match_variable
                  operator       = exclusion.value.operator
                  selector       = exclusion.value.selector
                }
              }
            }
          }
        }
      }
    }
  }

  tags = var.tags

  lifecycle {
    precondition {
      condition     = length(local.waf_domain_policy_custom_rule_clashes[each.key]) == 0
      error_message = "Custom rule names and priorities must be unique in the '${each.key}' domain WAF policy. Clashing: ${join(", ", local.waf_domain_policy_custom_rule_clashes[each.key])}."
    }
  }
}

# Domain-scoped security policy for each domain policy with domains. A domain-level policy takes precedence over
# the profile-level policy below for these domains only; every other domain keeps the profile-level policy.
# Associations are domain-scoped (custom domains, "/*") — never endpoint- or route-scoped.
resource "azurerm_cdn_frontdoor_security_policy" "domain" {
  for_each = toset(local.waf_attached_domain_policies)

  name                     = "${var.front_door_name}-waf-${each.key}-policy"
  cdn_frontdoor_profile_id = azurerm_cdn_frontdoor_profile.this.id

  security_policies {
    firewall {
      cdn_frontdoor_firewall_policy_id = azurerm_cdn_frontdoor_firewall_policy.domain[each.key].id

      association {
        patterns_to_match = ["/*"]

        dynamic "domain" {
          for_each = local.waf_domain_policy_domain_ids[each.key]
          content {
            cdn_frontdoor_domain_id = domain.value
          }
        }
      }
    }
  }
}

# Profile-level WAF security policy: covers every domain on the profile, including custom
# domains added later by front-door-delivery in other Terraform states. azurerm cannot
# express profile scope (isProfileLevel), so this uses the ARM API directly via azapi.
resource "azapi_resource" "waf_profile_security_policy" {
  type      = "Microsoft.Cdn/profiles/securityPolicies@2026-07-01"
  name      = "${var.front_door_name}-waf-profile-policy"
  parent_id = azurerm_cdn_frontdoor_profile.this.id

  body = {
    properties = {
      parameters = {
        type           = "WebApplicationFirewall"
        isProfileLevel = true
        wafPolicy = {
          id = azurerm_cdn_frontdoor_firewall_policy.this.id
        }
      }
    }
  }

  # A WAF policy can only be attached to a profile once. When upgrading from the
  # endpoint-scoped security policies, Terraform deletes those in parallel with this
  # create, so retry until the old attachment has gone.
  retry = {
    error_message_regex  = ["already attached to AFDX profile"]
    interval_seconds     = 15
    max_interval_seconds = 60
  }

  timeouts {
    create = "30m"
  }
}
