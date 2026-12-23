# Changelog

All notable changes to this repository are documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Releases are tagged
`v<build id>` by the Azure DevOps pipeline.

## [Unreleased]

### Added

- `front-door-platform`: domain-level WAF policies. The new optional `waf_domain_policies` input creates one
  WAF policy per entry, with exactly the managed and custom rules given, and attaches it to the entry's custom
  domains with a domain-scoped security policy (`/*`). Domains not listed keep the profile-level policy. New
  outputs `domain_waf_policy_names`, `domain_waf_policy_ids`, `domain_security_policy_ids` and
  `domain_policy_domain_ids`.
- `front-door-platform`: plan-time checks for duplicate domain ownership, domain name format, custom rule
  name/priority clashes and Azure WAF limits (exclusions, custom rules, RegEx rules, associations, security
  policies).
- `front-door-platform`: plan tests `domain_policies.tftest.hcl`.

### Changed

- `front-door-platform` compliance: `no_endpoint_security_policy.feature` is replaced by
  `domain_scoped_security_policy.feature`, which allows domain-scoped security policies (`/*`). The compliance
  fixture now includes domain policies so every generated WAF policy is checked.
- Spec Kit tooling files (`.specify/`, `.github/agents/`, `.github/prompts/`) are no longer tracked.

### Compatibility

- Existing callers are unaffected: with `waf_domain_policies` omitted, plans are identical to the previous
  release.
