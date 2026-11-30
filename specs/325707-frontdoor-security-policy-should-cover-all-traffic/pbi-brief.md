# PBI 325707: FrontDoor security policy should cover all traffic

Source: Azure DevOps work item #325707 (Bug, project `Platforms`, area `Platforms\Integration Platform`, parent #312962)

## Description

### Repro Steps

1. Deploy the shared Front Door from `UKHO/alz-front-door`. `terraform/main.tf` uses `front-door-platform` at `ref=v914027`.
2. In a delivery team's Terraform, use `front-door-delivery` to add a custom domain (for example `fss.admiralty.co.uk`) and a route linked to that domain.
3. In the Azure Portal, open Front Door profile → **Security policies**.
4. **Observed:** the only security policy is `{endpoint-name}-security-policy`. It is linked only to the endpoint's `*.azurefd.net` domain. Custom domains have **no WAF policy**, so their traffic is not inspected.
5. **Expected:** the shared WAF policy applies to all traffic on the profile, whatever the domain.

### Suggested Cause & Fix

- **Cause:** `modules/front-door-platform/waf.tf` in `UKHO/tfmodule-alz-front-door-compliant` creates `azurerm_cdn_frontdoor_security_policy.this` with one entry per shared endpoint. Its `association.domain` only contains `azurerm_cdn_frontdoor_endpoint.this[each.key].id`, the default `azurefd.net` domain. Custom domains are created later by `front-door-delivery` in each team's own Terraform state and are never added to a security policy.
- **Fix:** Azure Front Door now supports **profile-level** WAF policies. `Microsoft.Cdn/profiles/securityPolicies` has `isProfileLevel: true`, which is in the stable API `2026-07-01`. A profile-level policy covers every domain on the profile, including custom domains added later. `azurerm_cdn_frontdoor_security_policy` doesn't support profile scope yet (it only accepts domain associations), so:
  - Replace the per-endpoint `azurerm_cdn_frontdoor_security_policy` in `modules/front-door-platform/waf.tf` with one `azapi_resource` (`Microsoft.Cdn/profiles/securityPolicies@2026-07-01`) using `type = "WebApplicationFirewall"`, `wafPolicy.id` set to the shared WAF policy, and `isProfileLevel = true`.
  - Add the `azapi` provider to the platform module's `providers.tf`.
  - Remove the endpoint-level security policy once the profile-level policy is live. It is redundant because the profile policy covers the `azurefd.net` domain too.
- **Migration:** to avoid a gap in WAF coverage, release the profile-level policy first and remove the endpoint policy in a later release. Alternatively, use an explicit `depends_on` so the old policy is destroyed only after the new one is created.
- **Note:** domain- and route-level policies take precedence over profile-level policies. A delivery team adding its own policy would override the baseline, so a later governance or compliance check may be worth considering.
- **References:** [WAF on Azure Front Door – policy attachment scopes](https://learn.microsoft.com/en-us/azure/web-application-firewall/afds/afds-overview), [Microsoft.Cdn/profiles/securityPolicies 2026-07-01](https://learn.microsoft.com/en-us/azure/templates/microsoft.cdn/2026-07-01/profiles/securitypolicies)

## Acceptance Criteria

1. Given the `UKHO/tfmodule-alz-front-door-compliant` platform module is applied, when the profile's security policies are inspected, then a single security policy exists with `isProfileLevel = true` and references the shared WAF policy.
2. Given the `UKHO/tfmodule-alz-front-door-compliant` platform module, when it is planned, then no endpoint-scoped `azurerm_cdn_frontdoor_security_policy` is created.
3. Given the `UKHO/tfmodule-alz-front-door-compliant` compliance suite, when the platform fixture is planned without a profile-level WAF security policy, then the compliance test fails.
4. Given `UKHO/alz-front-door` is deployed with the new module release, when a request matching a WAF rule is sent to a custom domain created by `front-door-delivery`, then the request is logged or blocked by the shared WAF policy.
5. Given `UKHO/alz-front-door` is deployed with the new module release, when a request matching a WAF rule is sent to the endpoint's `azurefd.net` domain, then the request is still logged or blocked by the shared WAF policy.

## System Info

- **Services affected:** the shared platform Azure Front Door (Premium) WAF, which covers every route using a custom domain. This includes the tranche 1 services under #312962 (FSS, ExchangeSet, SCS, PKS, MSI, SOLAS) and the PoV services from #304439.
- **Environments:** all environments where the shared Front Door profile is deployed.
- **Infrastructure:** Azure Front Door profile, `azurerm_cdn_frontdoor_firewall_policy`, and `Microsoft.Cdn/profiles/securityPolicies`.
- **Code:**
  - `UKHO/tfmodule-alz-front-door-compliant`: `modules/front-door-platform/waf.tf`, `providers.tf`, `outputs.tf`
  - `UKHO/alz-front-door`: `terraform/main.tf`, `terraform/provider.tf`, `terraform/versions.tf`
- **Pipelines:** the `alz-front-door` deployment pipeline and the module compliance pipeline (`azure-pipelines.yml`).

## Child Tasks

1. **#325708 — [UKHO/tfmodule-alz-front-door-compliant] Add profile-level WAF security policy** — Add the `azapi` provider to `modules/front-door-platform/providers.tf`. Create an `azapi_resource` of type `Microsoft.Cdn/profiles/securityPolicies@2026-07-01` with `isProfileLevel = true`, `type = "WebApplicationFirewall"` and `wafPolicy.id` set to the shared WAF policy. Output the security policy ID and update the README.
2. **#325709 — [UKHO/tfmodule-alz-front-door-compliant] Add profile-level WAF compliance test** — Add a compliance feature under `modules/front-door-platform/compliance` that asserts a profile-level WAF security policy is planned. Release a new module version.
3. **#325710 — [UKHO/alz-front-door] Use the new module release** — Update the `front-door-platform` ref in `terraform/main.tf` and add the `azapi` provider to `versions.tf`/`provider.tf`. Deploy to each environment and confirm in the Portal or with `az afd security-policy list` that the profile-level policy is present. Check WAF coverage on a custom domain and the `azurefd.net` domain using WAF logs.
4. **#325711 — [UKHO/tfmodule-alz-front-door-compliant] Remove the endpoint-level security policy** — Once the profile-level policy is live everywhere, remove `azurerm_cdn_frontdoor_security_policy.this` from `modules/front-door-platform/waf.tf` and release a new version.
5. **#325712 — [UKHO/alz-front-door] Use the release without the endpoint policy** — Update the module ref, deploy, and confirm only the profile-level security policy remains. Update `specs/001-front-door-platform-iac/data-model.md` to show the profile-level association model.

## Linked Repositories

- UKHO/tfmodule-alz-front-door-compliant
- UKHO/alz-front-door
