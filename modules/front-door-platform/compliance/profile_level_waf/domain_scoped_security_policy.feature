Feature: Domain-level WAF security policies must be domain-scoped
  # The shared WAF policy is attached once, at profile level (see
  # profile_level_waf_policy.feature). Domain-level WAF policies (waf_domain_policies) are
  # attached with azurerm_cdn_frontdoor_security_policy, but only to whole custom domains ("/*").
  # Endpoint-scoped attachment stays prohibited: the module only accepts custom domain names and
  # always builds .../customDomains/<name> IDs, which plan tests assert
  # (tests/plan/domain_policies.tftest.hcl). Domain IDs are unknown in this fixture plan, so this
  # feature checks the association's structure.

  Scenario: Security policies attach a WAF policy to whole domains
    Given I have azurerm_cdn_frontdoor_security_policy defined
    Then it must contain security_policies
    And it must contain firewall
    And it must contain association
    And it must contain patterns_to_match
    And its value must match the "^/\*$" regex

  Scenario: Security policies attach a WAF firewall policy
    Given I have azurerm_cdn_frontdoor_security_policy defined
    Then it must contain security_policies
    And it must contain firewall
    And it must contain cdn_frontdoor_firewall_policy_id