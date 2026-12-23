output "front_door_id" {
  description = "The ID of the Front Door profile."
  value       = azurerm_cdn_frontdoor_profile.this.id
}

output "front_door_name" {
  description = "The name of the Front Door profile."
  value       = azurerm_cdn_frontdoor_profile.this.name
}

output "resource_group_name" {
  description = "The resource group name containing the Front Door."
  value       = var.resource_group_name
}

output "waf_policy_id" {
  description = "The ID of the WAF policy."
  value       = azurerm_cdn_frontdoor_firewall_policy.this.id
}

output "waf_security_policy_id" {
  description = "The ID of the profile-level WAF security policy that applies the shared WAF policy to every domain on the profile."
  value       = azapi_resource.waf_profile_security_policy.id
}

output "domain_waf_policy_names" {
  description = "Domain-level WAF policy names, keyed by waf_domain_policies key. Use these to query WAF logs by policy."
  value       = { for key, policy in azurerm_cdn_frontdoor_firewall_policy.domain : key => policy.name }
}

output "domain_waf_policy_ids" {
  description = "Domain-level WAF policy IDs, keyed by waf_domain_policies key."
  value       = { for key, policy in azurerm_cdn_frontdoor_firewall_policy.domain : key => policy.id }
}

output "domain_security_policy_ids" {
  description = "Domain-scoped security policy IDs, keyed by waf_domain_policies key. Only entries with at least one domain have one."
  value       = { for key, policy in azurerm_cdn_frontdoor_security_policy.domain : key => policy.id }
}

output "domain_policy_domain_ids" {
  description = "Custom domain IDs attached to each domain-level WAF policy, keyed by waf_domain_policies key."
  value       = local.waf_domain_policy_domain_ids
}
output "endpoint_ids" {
  description = "A map of endpoint IDs."
  value       = { for k, v in azurerm_cdn_frontdoor_endpoint.this : k => v.id }
}

output "endpoint_host_names" {
  description = "A map of endpoint host names."
  value       = { for k, v in azurerm_cdn_frontdoor_endpoint.this : k => v.host_name }
}

output "sku_name" {
  description = "The SKU name of the Front Door profile."
  value       = azurerm_cdn_frontdoor_profile.this.sku_name
}

output "secret_ids" {
  description = "(A map of Front Door secret IDs keyed by the secrets map key. Only populated when using customer-managed certificates. Empty when using AFD-managed certificates (default)."
  value       = { for k, v in azurerm_cdn_frontdoor_secret.this : k => v.id }
}
