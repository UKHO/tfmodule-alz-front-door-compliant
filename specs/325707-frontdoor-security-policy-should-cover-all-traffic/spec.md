# Feature Specification: Profile-level WAF coverage for the shared Front Door

Source PBI: Azure DevOps #325707

**Feature Branch**: `PBI#325707-FrontDoorProfileWAF` (feature `325707-frontdoor-security-policy-should-cover-all-traffic`)  
**Created**: 2026-11-30  
**Status**: Draft  
**Input**: Azure DevOps Bug #325707 "FrontDoor security policy should cover all traffic". Scope for this repo: Acceptance Criteria 1–3 and child tasks #325708, #325709, #325711 (see [pbi-brief.md](./pbi-brief.md)).

## Context

The `front-door-platform` module creates the shared Azure Front Door profile and its shared WAF policy. Today it attaches that WAF policy only to each shared endpoint's default `*.azurefd.net` domain. Delivery teams then add custom domains (for example `fss.admiralty.co.uk`) through `front-door-delivery`, in their own Terraform state. Those domains are never attached to any security policy, so **traffic to every custom domain bypasses the WAF**. Every tranche 1 service (FSS, ExchangeSet, SCS, PKS, MSI, SOLAS) and every PoV service is affected.

This feature makes the platform module attach the shared WAF policy at **profile scope**. All current and future domains on the profile are then inspected without delivery teams having to do anything. A compliance test guards against regression.

## Clarifications

### Session 2026-11-30

- Q: Release/migration strategy — two releases (add profile policy, later remove endpoint policies) or one release with explicit ordering? → A: ~~One release with explicit ordering~~ **Superseded during planning (see next bullet).**
- Q: (Plan-phase follow-up) Terraform cannot order the destruction of removed resources after the creation of new ones in a single apply. This was tested on Terraform 1.17.2 with orphaned resources, an empty `for_each` plus `depends_on`, `removed` blocks, and a create-before-destroy gate, and all of them destroyed concurrently with or before the create. Which migration approach? → A: **Two module releases.** Release 1 adds the profile-level policy and **keeps** the endpoint-scoped policies (#325708, #325709). Release 2, cut after release 1 is live in every environment, removes the endpoint-scoped policies (#325711). There is no temporary input and no coverage gap.
- Q: Should the profile-level policy be optional (opt-out toggle)? → A: **No toggle.** The profile-level WAF security policy is always created. There is no input to disable it.
- Q: How are AC 4–5 verified in live (host repo)? → A: Test traffic in dev only. Live is checked by listing the profile's security policies. This affects `UKHO/alz-front-door` only and is recorded here for cross-repo context.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Shared WAF protects every domain on the profile (Priority: P1)

As the platform team operating the shared Front Door, I want the shared WAF policy applied once at profile level. Then every domain on the profile is inspected, including custom domains delivery teams add later in their own state, and no team has to opt in.

**Why this priority**: This closes the security gap. Today custom-domain traffic for production services is not inspected at all.

**Independent Test**: Plan or apply the platform module and inspect the profile's security policies. Exactly one profile-scoped WAF security policy references the shared WAF policy. Adding a custom domain via `front-door-delivery` afterwards needs no change to the platform module for that domain to be covered.

**Acceptance Scenarios**:

1. **Given** the platform module is applied, **When** the profile's security policies are inspected, **Then** a single security policy exists that is marked profile-level and references the shared WAF policy. *(PBI AC 1)*
2. **Given** a custom domain is added to the profile by `front-door-delivery` after the platform module was applied, **When** the platform module is re-planned, **Then** no change is proposed for the security policy, and the domain is still covered by the profile-level policy.
3. **Given** the platform module is configured with one or more shared endpoints, **When** it is planned, **Then** the number of profile-level WAF security policies is exactly one, whatever the number of endpoints.

---

### User Story 2 - Endpoint-scoped security policies are retired (Priority: P2)

As the platform team, I want the redundant endpoint-scoped security policies removed **in a follow-up release**, cut once the profile-level policy (User Story 1) is live in every environment. Then no endpoint's default domain ever loses WAF coverage, and the profile ends up with one clear WAF attachment point.

**Why this priority**: The profile-level policy already covers the `azurefd.net` domains, so the old policies are redundant. They must stay until User Story 1 is live everywhere, because Terraform can't order their destruction after the new policy's creation within a single apply.

**Independent Test**: With release 1, plan and confirm both the profile-level policy and the endpoint-scoped policies are present. With release 2, plan and confirm no endpoint-scoped security policy is created. Upgrading a release 1 deployment to release 2 only destroys endpoint-scoped policies and leaves the profile-level policy unchanged.

**Acceptance Scenarios**:

1. **Given** release 1 of the platform module, **When** it is planned against an existing deployment, **Then** the profile-level policy is added and the endpoint-scoped policies are unchanged (no destroy).
2. **Given** release 2 of the platform module, **When** it is planned, **Then** no endpoint-scoped `azurerm_cdn_frontdoor_security_policy` is created. *(PBI AC 2)*
3. **Given** a deployment already on release 1, **When** it is upgraded to release 2, **Then** the only changes are destroying the endpoint-scoped policies, and the profile-level policy is unchanged.

---

### User Story 3 - Compliance suite enforces profile-level WAF (Priority: P2)

As a module maintainer, I want the compliance suite to fail if the platform module ever stops planning a profile-level WAF security policy. Then the coverage gap can't come back unnoticed.

**Why this priority**: This guards against regression. It's needed before release, but it doesn't change runtime protection by itself.

**Independent Test**: Run the compliance suite against the platform fixture as-is (it passes). Then run it against a plan without a profile-level WAF security policy (it fails).

**Acceptance Scenarios**:

1. **Given** the compliance suite, **When** the platform fixture is planned without a profile-level WAF security policy, **Then** the compliance test fails. *(PBI AC 3)*
2. **Given** the compliance suite, **When** the platform fixture is planned with the profile-level WAF security policy referencing the shared WAF policy, **Then** the compliance test passes.

---

### Edge Cases

- **Zero shared endpoints**: the profile-level policy is still created. Coverage depends on the profile, not on how many endpoints there are.
- **Delivery team attaches its own domain- or route-level security policy**: Azure gives that policy precedence over the profile-level baseline for that domain. This feature does not prevent it (see Out of Scope). It is documented in the module README so consumers know about it.
- **Shared WAF policy is replaced** (for example a name change forcing re-creation): the profile-level security policy follows the new WAF policy ID, and the plan doesn't leave the profile without a policy.
- **Upgrade from the currently pinned release (`v914027`) or any later release to release 1**: only adds the profile-level policy. Endpoint-scoped policies are untouched. Upgrade from release 1 to release 2 only destroys the endpoint-scoped policies (User Story 2).
- **Consumer skips release 1 and jumps straight to release 2**: the endpoint-scoped policies would be destroyed at the same time as the profile-level policy is created, leaving a short gap. Release 2's notes MUST say that release 1 must be applied first.
- **Coexistence during the release 1 period**: the endpoint-scoped (domain-level) policies take precedence for the `azurefd.net` domains, but they reference the same shared WAF policy, so the effective inspection is identical.
- **Profile not Premium**: out of scope. The module already enforces the Premium SKU.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The platform module MUST attach the shared WAF policy to the Front Door profile at profile scope, through exactly one security policy.
- **FR-002**: The profile-level security policy MUST reference the shared WAF policy created by the module, and MUST be marked profile-level so it covers every domain on the profile, including custom domains created later in other Terraform states.
- **FR-003**: Release 1 MUST keep creating the endpoint-scoped security policies unchanged. Release 2 MUST NOT create endpoint-scoped security policies.
- **FR-004**: Upgrading an existing deployment MUST NOT leave any domain on the profile without WAF coverage at any point. Release 1 MUST only add, and release 2 MUST only remove endpoint-scoped policies. Release 2's notes MUST require release 1 to have been applied first.
- **FR-005**: The platform module MUST expose the profile-level security policy's identifier as an output.
- **FR-006**: The compliance suite for the platform module MUST include a scenario that fails when no profile-level WAF security policy referencing the shared WAF policy is planned.
- **FR-007**: The module README MUST describe the profile-level WAF coverage, the new output, any new provider requirement for consumers, and the precedence caveat (domain- or route-level policies override the profile-level baseline).
- **FR-008**: The change MUST be shipped as two module versions (Git tags): release 1 (add profile-level policy, plus compliance test) and release 2 (remove endpoint-scoped policies). Each release MUST have notes describing the change and any consumer action needed.
- **FR-009**: Existing module inputs MUST stay backward compatible. Consumers MUST NOT need new mandatory inputs to adopt the release, apart from any new provider configuration the module requires.
- **FR-010**: The profile-level WAF security policy MUST always be created. The module MUST NOT expose an input to disable it.

### Key Entities

- **Front Door profile**: the shared Premium profile owned by the platform module. It is the scope the WAF baseline attaches to.
- **Shared WAF policy**: the single firewall policy created by the platform module (mode, managed rules, custom rules).
- **Profile-level security policy**: new. It links the shared WAF policy to the whole profile. There is one per profile.
- **Endpoint-scoped security policy**: existing. One per shared endpoint, linked only to that endpoint's `azurefd.net` domain. Being retired.
- **Custom domain**: created by delivery teams through `front-door-delivery` in separate state. Covered implicitly by the profile-level policy.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 100% of domains on the shared profile (default endpoint domains and all custom domains) are covered by the shared WAF policy once the release is applied.
- **SC-002**: Exactly 1 WAF security policy exists on the profile after release 2 is applied, down from one per shared endpoint.
- **SC-003**: Delivery teams need 0 changes to their Terraform for their custom domains to get WAF coverage.
- **SC-004**: During the upgrade there is 0 time when any profile domain has no WAF security policy.
- **SC-006**: Consumers need 2 sequential module version bumps (release 1, then release 2), each with 0 time without WAF coverage on any domain.
- **SC-005**: The compliance suite catches 100% of plans where the profile-level WAF security policy is missing (verified by a negative test).

## Assumptions

- The shared Front Door uses the Premium SKU. Profile-level security policies are supported on it, and the platform's configured Azure API version supports them.
- One shared WAF policy per profile is the intended baseline. Per-team WAF tuning is out of scope.
- The profile-level policy has no path patterns, so it inspects every request on every domain. This matches today's endpoint association, which uses `/*`.
- `front-door-delivery` does not need changes. It creates no security policies today.
- Deploying the release and verifying it in each environment happens in `UKHO/alz-front-door` (PBI AC 4–5, tasks #325710 and #325712) and is outside this repo's scope.

## Dependencies

- `UKHO/alz-front-door` consumes the release(s) from this repo. Its rollout depends on this repo's release being tagged first.

## Out of Scope

- Governance or compliance checks that stop delivery teams attaching their own domain- or route-level security policies, which would override the baseline. The PBI flags this as a possible later item.
- Changes to WAF rules, mode or managed rule sets.
- Changes to the `front-door-delivery` module.
