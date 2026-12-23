# Names, domain IDs and per-policy counts for the domain-level WAF policies (waf_domain_policies).
# The module applies each policy's rules as given; it doesn't combine them with the profile policy.

locals {
  waf_domain_policy_keys = sort(keys(var.waf_domain_policies))

  waf_domain_policy_names = { for key in local.waf_domain_policy_keys : key => "${var.waf_policy_name}${key}" }

  waf_domain_policy_domain_ids = {
    for key in local.waf_domain_policy_keys : key => [
      for name in var.waf_domain_policies[key].domain_names : "${azurerm_cdn_frontdoor_profile.this.id}/customDomains/${name}"
    ]
  }

  waf_attached_domain_policies = [for key in local.waf_domain_policy_keys : key if length(var.waf_domain_policies[key].domain_names) > 0]

  # Per-policy counts for Azure limits, keyed "(profile)" or the domain policy key.
  waf_policy_exclusion_counts = merge(
    {
      "(profile)" = sum(concat([0],
        [for rs in var.waf_managed_rules : length(rs.exclusions)],
        flatten([for rs in var.waf_managed_rules : [for group in rs.overrides : [for rule in group.rules : length(rule.exclusions)]]])
      ))
    },
    {
      for key in local.waf_domain_policy_keys : key => sum(concat([0],
        [for rs in var.waf_domain_policies[key].managed_rules : length(rs.exclusions)],
        flatten([for rs in var.waf_domain_policies[key].managed_rules : [for group in rs.overrides : [for rule in group.rules : length(rule.exclusions)]]])
      ))
    }
  )

  waf_policy_custom_rule_counts = merge(
    { "(profile)" = length(var.waf_custom_rules) },
    { for key in local.waf_domain_policy_keys : key => length(var.waf_domain_policies[key].custom_rules) }
  )

  waf_policy_regex_rule_counts = merge(
    { "(profile)" = length([for rule in var.waf_custom_rules : rule.name if anytrue([for mc in rule.match_conditions : mc.operator == "RegEx"])]) },
    {
      for key in local.waf_domain_policy_keys : key => length([
        for rule in var.waf_domain_policies[key].custom_rules : rule.name if anytrue([for mc in rule.match_conditions : mc.operator == "RegEx"])
      ])
    }
  )

  waf_policies_over_limits = [
    for policy, count in local.waf_policy_exclusion_counts : policy
    if count > 100 || local.waf_policy_custom_rule_counts[policy] > 100 || local.waf_policy_regex_rule_counts[policy] > 5
  ]

  waf_domain_policy_custom_rule_clashes = {
    for key in local.waf_domain_policy_keys : key => distinct(concat(
      [for name in var.waf_domain_policies[key].custom_rules[*].name : "name ${name}" if length([for other in var.waf_domain_policies[key].custom_rules[*].name : other if other == name]) > 1],
      [for priority in var.waf_domain_policies[key].custom_rules[*].priority : "priority ${priority}" if length([for other in var.waf_domain_policies[key].custom_rules[*].priority : other if other == priority]) > 1]
    ))
  }
}
