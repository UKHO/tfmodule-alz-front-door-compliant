variable "front_door_name" {
  description = "The name of the Front Door profile."
  type        = string
}

variable "resource_group_name" {
  description = "The name of the resource group in which to create the Front Door."
  type        = string
}

variable "sku_name" {
  description = "The SKU name of the Front Door profile. Possible values are Standard_AzureFrontDoor and Premium_AzureFrontDoor."
  type        = string
  default     = "Standard_AzureFrontDoor"
  validation {
    condition     = contains(["Standard_AzureFrontDoor", "Premium_AzureFrontDoor"], var.sku_name)
    error_message = "SKU name must be either Standard_AzureFrontDoor or Premium_AzureFrontDoor."
  }
}

variable "waf_policy_name" {
  description = "The name of the WAF policy."
  type        = string
}

variable "waf_mode" {
  description = "The mode of the WAF policy. Possible values are Detection and Prevention."
  type        = string
  default     = "Prevention"
  validation {
    condition     = contains(["Detection", "Prevention"], var.waf_mode)
    error_message = "WAF mode must be either Detection or Prevention."
  }
}

variable "waf_redirect_url" {
  description = "The redirect URL for the WAF policy."
  type        = string
  default     = null
}

variable "waf_custom_block_response_status_code" {
  description = "The custom block response status code for the WAF policy."
  type        = number
  default     = null
}

variable "waf_custom_block_response_body" {
  description = "The custom block response body for the WAF policy."
  type        = string
  default     = null
}

variable "waf_custom_rules" {
  description = "A list of custom rules for the profile-level WAF policy, managed by the platform team."
  type = list(object({
    name                           = string
    enabled                        = bool
    priority                       = number
    rate_limit_duration_in_minutes = optional(number)
    rate_limit_threshold           = optional(number)
    type                           = string
    action                         = string
    match_conditions = list(object({
      match_variable     = string
      operator           = string
      negation_condition = bool
      match_values       = list(string)
      transforms         = optional(list(string))
    }))
  }))
  default = []
}

variable "waf_managed_rules" {
  description = "A list of managed rules for the profile-level WAF policy."
  type = list(object({
    type    = string
    version = string
    action  = string
    exclusions = optional(list(object({
      match_variable = string
      operator       = string
      selector       = string
    })), [])
    overrides = optional(list(object({
      rule_group_name = string
      rules = list(object({
        rule_id = string
        enabled = bool
        action  = string
        exclusions = optional(list(object({
          match_variable = string
          operator       = string
          selector       = string
        })), [])
      }))
    })), [])
  }))
  default = [
    {
      type       = "Microsoft_DefaultRuleSet"
      version    = "2.1"
      action     = "Block"
      exclusions = []
      overrides  = []
    },
    {
      type       = "Microsoft_BotManagerRuleSet"
      version    = "1.0"
      action     = "Block"
      exclusions = []
      overrides  = []
    }
  ]
}

variable "waf_domain_policies" {
  description = <<-EOT
    Additional WAF policies attached to specific custom domains, keyed by a lowercase alphanumeric key
    (1-20 characters, used in the policy name). Each entry creates a WAF policy named
    <waf_policy_name><key> with exactly the rules given (the module doesn't combine them with the profile
    policy's rules) and, when domain_names is not empty, a domain-scoped security policy named
    <front_door_name>-waf-<key>-policy that attaches it to those domains with "/*".
    A domain-level policy replaces the profile-level policy for its domains, so each entry must contain the
    complete protection wanted for them. Domains not listed keep the profile-level policy.
    - domain_names: custom domain resource names (not host names or IDs) on this profile. A domain can be
      listed under one entry only, and must exist before it is listed. Leave empty to create the WAF policy
      without attaching it.
    - managed_rules / custom_rules: same shape as waf_managed_rules / waf_custom_rules.
  EOT
  type = map(object({
    domain_names = optional(list(string), [])
    managed_rules = list(object({
      type    = string
      version = string
      action  = string
      exclusions = optional(list(object({
        match_variable = string
        operator       = string
        selector       = string
      })), [])
      overrides = optional(list(object({
        rule_group_name = string
        rules = list(object({
          rule_id = string
          enabled = bool
          action  = string
          exclusions = optional(list(object({
            match_variable = string
            operator       = string
            selector       = string
          })), [])
        }))
      })), [])
    }))
    custom_rules = optional(list(object({
      name                           = string
      enabled                        = bool
      priority                       = number
      rate_limit_duration_in_minutes = optional(number)
      rate_limit_threshold           = optional(number)
      type                           = string
      action                         = string
      match_conditions = list(object({
        match_variable     = string
        operator           = string
        negation_condition = bool
        match_values       = list(string)
        transforms         = optional(list(string))
      }))
    })), [])
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for key in keys(var.waf_domain_policies) : key != "profile" && can(regex("^[a-z0-9]{1,20}$", key))])
    error_message = "waf_domain_policies keys must be 1-20 lowercase letters or digits (they form part of the WAF policy name) and cannot be \"profile\" (reserved: <front_door_name>-waf-profile-policy is the profile-level security policy)."
  }

  validation {
    condition     = alltrue([for policy in values(var.waf_domain_policies) : length(policy.managed_rules) > 0])
    error_message = "Each entry in waf_domain_policies needs at least one managed rule set (ALZ policy Deny-Waf-Fw-rules)."
  }

  validation {
    condition = alltrue(flatten([
      for policy in values(var.waf_domain_policies) : [
        for name in policy.domain_names : can(regex("^[a-zA-Z0-9][a-zA-Z0-9-]{0,258}[a-zA-Z0-9]$", name))
      ]
    ]))
    error_message = "waf_domain_policies domain_names must be custom domain resource names on this profile (2-260 letters, digits or hyphens, starting and ending with a letter or digit), not host names or resource IDs."
  }

  validation {
    condition     = alltrue([for policy in values(var.waf_domain_policies) : length(policy.domain_names) <= 225])
    error_message = "An entry in waf_domain_policies can list at most 225 domains (Azure Front Door Premium association limit per security policy)."
  }

  # Azure resource names are case-insensitive, so compare lowercased names.
  validation {
    condition = (
      length(flatten([for policy in values(var.waf_domain_policies) : policy.domain_names])) ==
      length(distinct([for name in flatten([for policy in values(var.waf_domain_policies) : policy.domain_names]) : lower(name)]))
    )
    error_message = "Each domain in waf_domain_policies must be listed once (names are case-insensitive), under one entry only. Listed more than once: ${join(", ", distinct([for name in flatten([for policy in values(var.waf_domain_policies) : policy.domain_names]) : lower(name) if length([for other in flatten([for policy in values(var.waf_domain_policies) : policy.domain_names]) : other if lower(other) == lower(name)]) > 1]))}."
  }
}

variable "shared_endpoints" {
  description = "A map of shared endpoints that delivery teams will use."
  type = map(object({
    name    = string
    enabled = bool
    tags    = optional(map(string), {})
  }))
}

variable "key_vault_name" {
  description = "(Optional - Deprecated) The name of the Key Vault containing certificates for Front Door secrets. Only required when using customer-managed certificates instead of AFD-managed certificates. Leave null (default) to use AFD-managed certificates."
  type        = string
  default     = null
}

variable "key_vault_resource_group_name" {
  description = "(Optional - Deprecated) The resource group containing the Key Vault. Only required when key_vault_name is specified for customer-managed certificates."
  type        = string
  default     = null
}

variable "secrets" {
  description = "(Optional - Deprecated) A map of Key Vault certificates to import as Front Door secrets. Only used with customer-managed certificates. Leave empty (default) to use AFD-managed certificates."
  type = map(object({
    name                     = string
    key_vault_certificate_id = string
  }))
  default = {}
}

variable "tags" {
  description = "A mapping of tags to assign to the resources."
  type        = map(string)
  default     = {}
}
