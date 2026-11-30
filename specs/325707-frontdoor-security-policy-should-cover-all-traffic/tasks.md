---

description: "Task list for 325707 — profile-level WAF coverage (front-door-platform module)"
---

# Tasks: Profile-level WAF coverage for the shared Front Door

**Input**: Design documents from `specs/325707-frontdoor-security-policy-should-cover-all-traffic/`
**Prerequisites**: [plan.md](./plan.md), [spec.md](./spec.md), [research.md](./research.md), [data-model.md](./data-model.md), [contracts/module-interface.md](./contracts/module-interface.md)
**Source PBI**: Azure DevOps #325707. Child tasks: #325708 (US1), #325709 (US3), #325711 (US2)

**Tests**: Included. AC 3 requires a compliance test, and constitution V/VI require plan and compliance tests.

**Release mapping**: Phases 1–4 + Release 1 checkpoint → **module release 1**. Phase 5 → **module release 2**, which is **blocked** until `UKHO/alz-front-door` records phase 1 live verification.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies)
- **[Story]**: US1 = profile-level coverage (P1), US2 = retire endpoint policies (P2), US3 = compliance guard (P2)

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Add the azapi provider wherever the platform module is planned.

- [X] T001 Add `azapi = { source = "Azure/azapi", version = ">= 2.14.0, < 3.0.0" }` to `required_providers` in `modules/front-door-platform/providers.tf`
- [X] T002 [P] Add `azapi` to `required_providers` and add `provider "azapi" {}` in `modules/front-door-platform/compliance/fixture/providers.tf`

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: Plan-test runner, so US1 tests can run locally and in CI.

- [X] T003 [P] Create `scripts/Invoke-PlanTests.ps1` (PowerShell 7.4, `Set-StrictMode`, same style as `scripts/Invoke-TfValidate.ps1`). It runs `terraform init -backend=false` and `terraform test -test-directory=tests/plan` in `modules/front-door-platform` and fails on a non-zero exit
- [X] T004 Wire `scripts/Invoke-PlanTests.ps1` into `scripts/Invoke-CiChecks.ps1` (after validate/docs, before compliance) and add a `pwsh: scripts/Invoke-PlanTests.ps1` step, "Plan tests (terraform test)", to the Validate stage static-checks job in `azure-pipelines.yml`

**Checkpoint**: `./scripts/Invoke-PlanTests.ps1` runs and reports "no tests" or passes.

---

## Phase 3: User Story 1 — Shared WAF protects every domain on the profile (Priority: P1) 🎯 MVP · #325708

**Goal**: The module creates exactly one profile-level WAF security policy that references the shared WAF policy (AC 1).

**Independent Test**: `./scripts/Invoke-PlanTests.ps1` passes, and the compliance fixture plan shows `module.platform.azapi_resource.waf_profile_security_policy will be created` with `isProfileLevel = true`.

### Tests for User Story 1

- [X] T005 [US1] Create `modules/front-door-platform/tests/plan/security_policy.tftest.hcl`. Use `mock_provider "azurerm"` and `mock_provider "azapi"`, plus `override_resource` for `azurerm_cdn_frontdoor_profile.this` and `azurerm_cdn_frontdoor_firewall_policy.this` so their IDs are known. Base variables come from `compliance/compliance.tfvars`. It must assert:
  - `azapi_resource.waf_profile_security_policy.type == "Microsoft.Cdn/profiles/securityPolicies@2026-07-01"`
  - `body.properties.parameters.isProfileLevel == true`
  - `body.properties.parameters.type == "WebApplicationFirewall"`
  - `wafPolicy.id == azurerm_cdn_frontdoor_firewall_policy.this.id`
  - `parent_id == azurerm_cdn_frontdoor_profile.this.id`
  - `name == "${var.front_door_name}-waf-profile-policy"`
  - `length(azurerm_cdn_frontdoor_security_policy.this) == length(var.shared_endpoints)` (release 1 keeps them)

  Add a second run with two `shared_endpoints` that asserts the profile-level policy is still a single resource. Add a third run with `shared_endpoints = {}` that asserts the profile-level policy is still created and there are zero endpoint-scoped policies (spec edge case "zero shared endpoints"). Run it and confirm it **fails** before T006.

### Implementation for User Story 1

- [X] T006 [US1] Add `resource "azapi_resource" "waf_profile_security_policy"` to `modules/front-door-platform/waf.tf`, per [data-model.md](./data-model.md). Use type `Microsoft.Cdn/profiles/securityPolicies@2026-07-01`, name `"${var.front_door_name}-waf-profile-policy"`, `parent_id = azurerm_cdn_frontdoor_profile.this.id`, and body `properties.parameters = { type = "WebApplicationFirewall", isProfileLevel = true, wafPolicy = { id = azurerm_cdn_frontdoor_firewall_policy.this.id } }`. Leave `azurerm_cdn_frontdoor_security_policy.this` **unchanged**. No toggle variable (FR-010)
- [X] T007 [US1] Add `output "waf_security_policy_id"` (value `azapi_resource.waf_profile_security_policy.id`, with a description) to `modules/front-door-platform/outputs.tf`
- [X] T008 [P] [US1] Add `azapi` to `required_providers` and add `provider "azapi" {}` in `examples/platform-deployment/main.tf`
- [X] T009 [P] [US1] Add `azapi` to `required_providers` and add `provider "azapi" {}` in `examples/private-link/main.tf`
- [X] T010 [US1] Regenerate `modules/front-door-platform/README.md` with `./scripts/Invoke-TfDocs.ps1`. Add or update the manual sections:
  - "Profile-level WAF coverage" (what it covers, and that domain/route-level policies take precedence, so consumers must not grant `securityPolicies/write` to delivery teams)
  - "Provider requirements" (consumers must declare `azapi`)
  - "Upgrade notes — release 1" (adds 1 resource, destroys nothing)
- [X] T011 [US1] Run `./scripts/Invoke-PlanTests.ps1` and confirm T005 now passes

**Checkpoint**: US1 is complete. The module plans one profile-level policy alongside the existing endpoint policies.

---

## Phase 4: User Story 3 — Compliance suite enforces profile-level WAF (Priority: P2) · #325709

**Goal**: The compliance suite fails when no profile-level WAF security policy is planned (AC 3).

**Independent Test**: `Invoke-TfCompliance.ps1` reports `front-door-platform/profile_level_waf` **PASS** on the fixture plan, and the negative self-test reports it **FAILED as expected** on a plan without the azapi resource.

- [X] T012 [US3] Create `modules/front-door-platform/compliance/profile_level_waf/profile_level_waf_policy.feature`. Use a header comment linking PBI #325707 AC 3. Add an `@noskip` scenario:
  - `Given I have azapi_resource defined`
  - `Then it must contain body` / `And it must contain properties` / `And it must contain parameters`
  - `And its isProfileLevel must be "true"`, plus a scenario asserting `type` is `"WebApplicationFirewall"` (the `When its type is` filter was dropped, per T014)
- [X] T013 [US3] Update `scripts/Invoke-TfCompliance.ps1`:
  - Add `"profile_level_waf"` to the `front-door-platform` `Suites` list.
  - Add a negative self-test after the platform suites. It generates `tfplan-negative` with `-target=module.platform.azurerm_cdn_frontdoor_firewall_policy.this`, converts it to JSON, runs terraform-compliance with `-f compliance/profile_level_waf`, and records a failure if the suite **passes**. Clean up the negative plan files in `finally`.
- [X] T014 [US3] Run `./scripts/Invoke-TfCompliance.ps1 -SubscriptionId <dev-sub>` locally with `ARM_USE_CLI=true` (see [research.md R6](./research.md#r6-offline-compliance-plan-generation-existing-behaviour)) or via the PR pipeline. Confirm the suite **passes** on the full fixture plan and the negative self-test **fails as expected**. Explicitly check that `When its type is "Microsoft.Cdn/…"` filters on the azapi **attribute** `type`, not the resource type `azapi_resource`. If the positive case fails or skips, fall back to dropping the `When its type is` filter and asserting `body` → `properties` → `parameters` → `type` is `WebApplicationFirewall` and `isProfileLevel` is `true`. The platform module has only one `azapi_resource`. Record the final syntax in [research.md R5](./research.md#r5-compliance-test-that-fails-when-the-profile-level-policy-is-missing-ac-3).

**Checkpoint**: US1 and US3 are complete, so release 1 is ready.

---

## Release 1 checkpoint

- [ ] T015 *(partially done 2026-11-30: `terraform fmt -check`, `Invoke-TfValidate.ps1`, `Invoke-PlanTests.ps1` and the profile_level_waf compliance suite plus negative self-test pass locally, and `examples/platform-deployment` validates. TFLint, terraform-docs `--output-check` and Snyk aren't installed locally, so they run in the PR pipeline. `examples/private-link` fails `terraform init` on a pre-existing, unrelated `tags` argument to `front-door-delivery`.)* Run `./scripts/Invoke-CiChecks.ps1` (fmt, lint, validate, docs, plan tests, compliance) and resolve any findings, including Snyk IaC on `modules/front-door-platform`
- [ ] T016 Open PR 1 from `PBI#325707-FrontDoorProfileWAF` (title referencing AB#325707, #325708, #325709). Merge it, then record the `TagRelease` tag (`v<BuildId>`) in [quickstart.md](./quickstart.md) and [contracts/module-interface.md](./contracts/module-interface.md), and **hand the tag to `UKHO/alz-front-door`** (host phase 1)

---

## Phase 5: User Story 2 — Endpoint-scoped security policies are retired (Priority: P2) · #325711

**⚠ BLOCKED** until `UKHO/alz-front-door` records phase 1 verification in **dev and live** (its `specs/325707-…/verification.md`).

**Goal**: Release 2 stops creating endpoint-scoped security policies (AC 2), and upgrading from release 1 only destroys them.

**Independent Test**: The fixture plan has no `azurerm_cdn_frontdoor_security_policy`. The plan tests pass. `no_endpoint_security_policy.feature` passes.

- [ ] T017 [US2] Create a follow-up branch from `main` after release 1 (for example `PBI#325707-FrontDoorProfileWAF-r2`)
- [ ] T018 [US2] Delete `resource "azurerm_cdn_frontdoor_security_policy" "this"` from `modules/front-door-platform/waf.tf`
- [ ] T019 [US2] In `modules/front-door-platform/tests/plan/security_policy.tftest.hcl`, remove the release 1 endpoint-policy count assertion. Keep all profile-level assertions
- [ ] T020 [P] [US2] Create `modules/front-door-platform/compliance/profile_level_waf/no_endpoint_security_policy.feature` with `Given I have azurerm_cdn_frontdoor_security_policy defined` / `Then it must fail`
- [ ] T021 [US2] Regenerate `modules/front-door-platform/README.md`. Add "Upgrade notes — release 2": destroys N endpoint-scoped policies, and **release 1 must already be applied**, otherwise there is a coverage gap
- [ ] T022 [US2] Run `./scripts/Invoke-CiChecks.ps1`. Open PR 2 (AB#325707, #325711), merge it, record the release 2 tag, and hand it to `UKHO/alz-front-door` (host phase 2)

**Checkpoint**: All user stories are complete.

---

## Phase 6: Polish & Cross-Cutting Concerns

- [ ] T023 [P] Update [quickstart.md](./quickstart.md) and [contracts/module-interface.md](./contracts/module-interface.md) with the actual release 1 and 2 tags and any terraform-compliance syntax changes made in T014
- [ ] T024 [P] Remove local artefacts (`tfplan*`, `.terraform/`) and confirm `git status` shows only intended files

---

## Dependencies & Execution Order

- **Setup (T001–T002)** → **Foundational (T003–T004)** → **US1 (T005–T011)** → **US3 (T012–T014)** → **Release 1 (T015–T016)** → *(external gate: host phase 1 live)* → **US2 (T017–T022)** → **Polish**
- T005 must exist and fail before T006 (test-first).
- T012–T013 depend on T002 (the fixture can plan azapi) and T006 (the resource exists for the positive case).
- US2 depends on release 1 being live in every consumer environment (FR-004). It is not parallelisable with the host's phase 1.

### Parallel opportunities

- T001 ∥ T002 ∥ T003. T008 ∥ T009. T020 can be written alongside T018–T019. T023 ∥ T024.

## Coverage map

| PBI item | Tasks |
|---|---|
| AC 1 — single profile-level policy referencing the shared WAF | T005, T006, T011 |
| AC 2 — no endpoint-scoped policy planned | T018, T019, T020 |
| AC 3 — compliance fails without profile-level policy | T012, T013, T014 |
| #325708 — azapi provider, azapi resource, output, README | T001, T006, T007, T010 |
| #325709 — compliance feature, new module version | T012–T016 |
| #325711 — remove endpoint-level policy, new version | T017–T022 |
