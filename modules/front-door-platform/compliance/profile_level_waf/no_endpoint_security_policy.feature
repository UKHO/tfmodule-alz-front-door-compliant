Feature: WAF must not be attached through endpoint-scoped security policies
  # Requirement: PBI #325707 AC 2 — no endpoint-scoped azurerm_cdn_frontdoor_security_policy
  # is planned. The shared WAF policy is attached once, at profile level; Azure rejects a
  # second attachment of the same WAF policy to the profile, and endpoint-scoped policies
  # would also take precedence over the profile-level baseline for their domains.

  Scenario: No endpoint-scoped security policies are planned
    Given I have azurerm_cdn_frontdoor_security_policy defined
    Then it must fail
