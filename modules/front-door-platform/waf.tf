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
