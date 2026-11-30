Feature: Shared WAF policy must cover every domain on the Front Door profile
  # Requirement: PBI #325707 AC 3 — the compliance suite fails when the platform
  # fixture is planned without a profile-level WAF security policy.
  # Endpoint-scoped security policies only cover the endpoints' azurefd.net domains;
  # custom domains added by front-door-delivery are only inspected by a profile-level
  # policy (Microsoft.Cdn/profiles/securityPolicies, isProfileLevel = true).
  # @noskip makes a scenario FAIL (rather than skip) when no azapi_resource is planned.
  # The platform module plans exactly one azapi_resource: the profile-level security policy.

  @noskip
  Scenario: A profile-level WAF security policy is planned
    Given I have azapi_resource defined
    Then it must contain body
    And it must contain properties
    And it must contain parameters
    And its isProfileLevel must be "true"

  @noskip
  Scenario: The profile-level security policy is a WAF policy
    Given I have azapi_resource defined
    Then it must contain body
    And it must contain properties
    And it must contain parameters
    And its type must be "WebApplicationFirewall"
