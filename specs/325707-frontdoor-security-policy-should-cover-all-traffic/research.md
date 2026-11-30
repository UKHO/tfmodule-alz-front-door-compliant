# Research: Profile-level WAF coverage for the shared Front Door

**Feature**: `325707-frontdoor-security-policy-should-cover-all-traffic` | **Date**: 2026-11-30 | **Spec**: [spec.md](./spec.md)

All findings below were verified on 2026-11-30 with Terraform 1.17.2 on the author's workstation unless marked otherwise.

## R1. How to create a profile-level WAF security policy

- **Decision**: Use `azapi_resource` with `type = "Microsoft.Cdn/profiles/securityPolicies@2026-07-01"` and `parent_id = azurerm_cdn_frontdoor_profile.this.id`. The body is `properties.parameters = { type = "WebApplicationFirewall", isProfileLevel = true, wafPolicy = { id = azurerm_cdn_frontdoor_firewall_policy.this.id } }`, with no `associations`.
- **Rationale**: `azurerm_cdn_frontdoor_security_policy` (latest azurerm in this repo's lock range is 4.81.0; registry latest is 5.15.0) only models domain associations and has no profile-level flag. In API `2026-07-01`, `SecurityPolicyWebApplicationFirewallParameters` adds `isProfileLevel: bool`, and `associations` is **optional** ([ARM reference](https://learn.microsoft.com/en-us/azure/templates/microsoft.cdn/2026-07-01/profiles/securitypolicies)).
- **Verified**: A temp copy of `modules/front-door-platform` with this resource planned successfully through the platform compliance fixture: `Plan: 5 to add` (profile, endpoint, WAF policy, endpoint security policy, and the new azapi security policy). The plan JSON has `type = "Microsoft.Cdn/profiles/securityPolicies@2026-07-01"` and `body.properties.parameters.isProfileLevel = true`. `wafPolicy.id` is unknown at plan time because it's computed from the firewall policy.
- **Alternatives considered**:
  - `azurerm_cdn_frontdoor_security_policy` listing every domain: rejected. Custom domains live in delivery teams' separate states, which is the root cause.
  - ARM template deployment (`azurerm_resource_group_template_deployment`): rejected. It has poor plan visibility and isn't idiomatic next to azapi.
  - Waiting for azurerm support: rejected. It's unscheduled, and the security gap is live.

## R2. AzAPI provider version and schema validation

- **Decision**: Use `Azure/azapi` `>= 2.14.0, < 3.0.0` and keep `schema_validation_enabled` at its default (`true`).
- **Rationale**: 2.14.0 (released 2026-11-17) is the latest and embeds the `Microsoft.Cdn` `2026-07-01` schema. Planning the probe with validation on succeeded, so typos in the body fail at plan time.
- **Alternatives considered**: Disabling schema validation was rejected because it loses plan-time checking. Using an older azapi was rejected because it's unverified against `2026-07-01`.

## R3. Can endpoint-scoped policies be removed in the same release, ordered after the profile-level policy is created?

- **Decision**: **No. Use two releases** (clarified with the user on 2026-11-30, recorded in spec Clarifications). Release 1 adds the azapi profile-level policy and leaves `azurerm_cdn_frontdoor_security_policy.this` unchanged. Release 2 deletes that resource block.
- **Rationale**: Terraform 1.17.2 was probed with local `terraform_data` resources, upgrading from a state with two "old" instances to config with a slow-creating "new" resource. In every variant, the old instances were destroyed concurrently with or before the new one was created:

  | Variant | Result |
  |---|---|
  | Old block deleted (orphaned instances) | Destroys ran before/alongside create |
  | Old block kept, `for_each = toset([])`, `depends_on = [new]` | Destroys ran before/alongside create |
  | `removed { from = old; lifecycle { destroy = true } }` | Destroys ran before/alongside create |
  | CBD "gate" (`terraform_data` with `create_before_destroy`, old `depends_on` gate, gate `triggers_replace = new.id`) | Destroys ran first; gate replaced after |

  `depends_on` only orders creates and updates, and reverse-orders destroys. Terraform never makes the destroy of a removed instance wait for an unrelated create.
- **Alternatives considered**: B1, one release with a temporary `remove_endpoint_security_policies` input and two consumer deploys, was rejected by the user. B2, a single apply accepting a minutes-long gap plus 409 conflict risk on the profile, was rejected.

## R4. Coexistence during the release 1 period

- **Decision**: Accept that, between release 1 and release 2, each `azurefd.net` domain is covered by **both** its endpoint-scoped (domain-level) policy and the profile-level policy.
- **Rationale**: Microsoft documents attachment precedence as route > domain > profile ([WAF on AFD – policy attachment scopes](https://learn.microsoft.com/en-us/azure/web-application-firewall/afds/afds-overview)), which implies coexistence is supported. Both reference the same WAF policy, so the effective inspection is identical.
- **Risk**: Not yet proven by a real apply. The first real apply is `UKHO/alz-front-door` dev (phase 1), because this repo's CI does not apply the platform module. Mitigation: host dev deployment plus `az afd security-policy list` verification before live (see host plan).

## R5. Compliance test that fails when the profile-level policy is missing (AC 3)

- **Decision**: Add a `profile_level_waf` suite under `modules/front-door-platform/compliance/` with `@noskip` scenarios (`Given I have azapi_resource defined`) that drill into `body` → `properties` → `parameters` and assert `isProfileLevel` is `"true"` and `type` is `"WebApplicationFirewall"`. Register the suite in `scripts/Invoke-TfCompliance.ps1`. Add a **negative self-test** to the script: generate a second plan with `-target=module.platform.azurerm_cdn_frontdoor_firewall_policy.this`, which has no azapi resource, and require the `profile_level_waf` suite to **fail** against it.
- **Rationale**: A plain `Given … defined` *skips* rather than fails when no resource matches. `@noskip` turns that into a failure, which is exactly AC 3. The negative self-test proves AC 3 automatically on every CI run, with no extra fixture directory.
- **Alternatives considered**: A separate negative fixture directory was rejected as duplicated config. Hand-crafted plan JSON was rejected as brittle across Terraform versions.
- **Note**: Final syntax was verified locally on 2026-11-30 with `uvx --python 3.11 terraform-compliance` (v1.17.2) against real fixture plans:
  - Positive plan: 2/2 scenarios pass.
  - Negative `-target` plan: both scenarios fail with "Can not find azapi_resource defined".
  - Mutated plan with `isProfileLevel: false`: fails with "Can not find true in isProfileLevel property".

  The `When its type is "Microsoft.Cdn/…"` filter was **not used**, because it risks matching the resource type and the platform module plans exactly one `azapi_resource`. Scenarios drill `body` → `properties` → `parameters` instead. Release 2 adds a second scenario asserting **no** `azurerm_cdn_frontdoor_security_policy` is planned (`Given I have azurerm_cdn_frontdoor_security_policy defined` / `Then it must fail`).

## R6. Offline compliance plan generation (existing behaviour)

- **Finding**: The **unmodified** platform compliance fixture can't plan with the synthetic offline credentials in `Invoke-TfCompliance.ps1`. azurerm 4.81.0 fails with `building account: could not acquire access token` (AADSTS700038). In CI the job federates via OIDC first, so this doesn't affect the pipeline. Locally you need real credentials (`az login` plus `ARM_USE_CLI=true`).
- **Decision**: This is pre-existing and out of scope. azapi reads the same `ARM_*` variables and the same CLI or OIDC credentials, so it adds no new auth requirement. It's noted in quickstart.md.

## R7. Plan tests (constitution Principle V)

- **Decision**: Add `modules/front-door-platform/tests/plan/security_policy.tftest.hcl`, run with `terraform test` from the module directory. Use `mock_provider "azurerm"` and `mock_provider "azapi"`, plus `override_resource` for the profile and firewall policy so IDs are known. Assert: exactly one `azapi_resource.waf_profile_security_policy`, `type` is the `2026-07-01` securityPolicies type, `body.properties.parameters.isProfileLevel == true`, `wafPolicy.id == azurerm_cdn_frontdoor_firewall_policy.this.id`, and `parent_id == azurerm_cdn_frontdoor_profile.this.id`. In release 1, also assert that `length(azurerm_cdn_frontdoor_security_policy.this) == length(var.shared_endpoints)`. In release 2, replace that with an assertion that the resource no longer exists, done by removing the check and relying on the compliance scenario.
- **Rationale**: Plan tests give fast, credential-free feedback, and they can check the WAF-policy linkage that the compliance plan JSON can't see because the ID is unknown there. The module has no `tests/plan/` today. This adds one scoped to the change and doesn't try to backfill the whole module.
- **Pipeline**: Add a `terraform test` step for `modules/front-door-platform` (plan tests only) to the Validate stage, via a new `scripts/Invoke-PlanTests.ps1` that follows the existing script conventions.

## R8. Consumer impact

- **Decision**: Release 1 adds a required provider (`Azure/azapi`). Consumers must add it to `required_providers`. Terraform otherwise creates an implicit empty `provider "azapi" {}`, which works with `ARM_*` or CLI auth, but declaring it explicitly is best practice. Update `examples/platform-deployment` and `examples/private-link` accordingly. The `front-door-delivery` module and `tests/fixture/` (which builds its own profile) are unaffected.
- **Release mechanics**: Merges to `main` are tagged `v$(Build.BuildId)` by the `TagRelease` stage in `azure-pipelines.yml`. The GitHub `release.yml` publishes notes from commit messages. Release 1 and release 2 are two separate merges, so two tags. The repo has no `CHANGELOG.md` today (constitution VIII deviation), so release notes go in the module README "Upgrade notes" section and in the PR/commit messages. Adding a changelog is out of scope.

## R9. Security policy naming

- **Decision**: Use the name `"${var.front_door_name}-waf-profile-policy"`. It's derived, so there's no new input (FR-009).
- **Rationale**: It's unique per profile and readable in the Portal. Security policy names allow alphanumerics and hyphens, and front door names are already restricted to that charset (≤ 64 characters).
