<!--
SYNC IMPACT REPORT
==================
Version change: 0.0.0 → 1.0.0 (MAJOR: Initial constitution — new governance baseline)

Modified principles: N/A (initial creation)

Added sections:
  - Core Principles (I–IX)
  - Module Structure Standards
  - Governance

Removed sections: N/A (initial creation)

Templates requiring updates:
  ✅ .specify/memory/constitution.md — this file (created)
  ⚠  .specify/templates/plan-template.md — Constitution Check gates reference generic
     gates; feature plans SHOULD add Terraform-specific gates from Section II/V/VI.
  ⚠  .specify/templates/spec-template.md — No Terraform-specific requirement
     categories present; feature specs SHOULD include policy-compliance and
     security acceptance scenarios aligned to Principles II and VI.
  ⚠  .specify/templates/tasks-template.md — Path conventions are generic; plans
     SHOULD use the canonical module layout described in Section II below.

Follow-up TODOs:
  TODO(RATIFICATION_DATE): Confirm original project ratification date if different
  from 2026-03-20.
-->

# tfmodule-alz-front-door-compliant Constitution

## Core Principles

### I. IaC Code Quality & Formatting

All Terraform code MUST pass `terraform fmt` without diff and MUST pass TFLint
with the `azurerm` ruleset enabled before any change is merged. TFLint enforces
idiomatic Terraform conventions (naming, type declarations, deprecated
arguments) beyond what `terraform fmt` covers.

Modules MUST be decomposed into logically grouped files rather than a single
`main.tf`. Required groupings include, but are not limited to:

- `main.tf` — resource orchestration and local values
- `variables.tf` — all input variable declarations
- `outputs.tf` — all output declarations
- `versions.tf` — `terraform` and `required_providers` blocks
- `network.tf` — network resources (VNets, subnets, NSGs, routes, Front Door
  endpoints/origins/routes)
- `rbac.tf` — role assignments and managed identity configurations
- `diagnostics.tf` — diagnostic settings, Log Analytics workspace links,
  monitoring alerts
- `policy.tf` — policy assignments scoped to resources managed by this module

Additional grouping files (e.g., `waf.tf`, `dns.tf`) MUST be created when a
grouping would otherwise make a single file exceed ~150 logical lines.

**Rationale**: Consistent formatting and enforced conventions reduce cognitive
load during review and prevent accumulated drift from Terraform best practices.
Logical file splitting makes large modules navigable and reviewable in isolation.

### II. Policy-Compliant & ALZ-Aligned Configuration

All Terraform modules in this repository provision Azure resources via the
`azurerm` provider and MUST produce configurations that are compliant with the
Azure Landing Zone (ALZ) policy sets in scope for UKHO. This means:

- Every variable required to satisfy an ALZ built-in or custom policy assignment
  MUST be declared as mandatory (no `default` value).
- Resources MUST be provisioned with attributes that satisfy DENY and AUDIT
  policies active in the ALZ management group hierarchy (e.g., diagnostic
  settings, TLS minimums, SKU restrictions, HTTPS-only flags, private endpoint
  requirements where mandated).
- The module MUST NOT silently bypass policies via exemptions; any intentional
  exemption MUST be explicitly documented in the module README.md.

**Rationale**: Deploying non-compliant resources causes pipeline failures and
operational risk. Encoding compliance in module defaults and mandatory variables
shifts errors left to authoring time rather than deployment time.

### III. Variable Validation

Every input variable MUST include a `description` and a `type` constraint.
Variables with constrained value sets (enumerations, SKUs, regions, tier names)
MUST use `validation` blocks that produce actionable error messages explaining
the valid options.

Mandatory policy-compliance variables MUST have no default value so that
omitting them causes an immediate, descriptive Terraform error rather than a
silent misconfiguration.

Example pattern:
```hcl
variable "sku_name" {
  type        = string
  description = "SKU for the Front Door profile. Must be 'Premium_AzureFrontDoor'."
  validation {
    condition     = contains(["Premium_AzureFrontDoor"], var.sku_name)
    error_message = "sku_name must be 'Premium_AzureFrontDoor' to satisfy ALZ policy."
  }
}
```

**Rationale**: Validation blocks surface misconfiguration at plan time with
clear guidance, reducing trial-and-error cycles and support burden.

### IV. Composability, Shared Modules & Environment-Awareness

Modules MUST be designed as composable units: they accept inputs, produce
outputs, and impose no side-effects outside their declared resource scope.

- Shared UKHO Terraform modules published in the organisation's registry or
  git-based module source MUST be consumed in preference to re-implementing
  equivalent patterns locally.
- Modules MUST NOT hard-code environment-specific values (subscription IDs,
  resource group names, tags, SKUs). All environment-differentiated values MUST
  be driven through variables or `tfvars` files per environment.
- Cross-cutting concerns (tagging, naming conventions, diagnostic sink
  configuration) MUST be composed via shared child modules, not copy-pasted.

**Rationale**: Composability enables reuse across environments and reduces
maintenance surface; shared modules ensure consistent implementation of
organisation-wide standards.

### V. Test-Driven Infrastructure (Terraform Testing Framework)

Infrastructure MUST be tested using the Terraform Testing Framework (`.tftest.hcl`
files written in HCL). Two layers of tests MUST be provided per module:

**Layer 1 — Plan Tests** (`tests/plan/`):
- Execute against `terraform plan` only; no backend or real credentials required.
- MUST assert expected resource types, counts, attribute values, and structural
  relationships (e.g., origin references correct endpoint).
- MUST be executable in CI without any Azure subscription access.

**Layer 2 — Apply Tests** (`tests/apply/`):
- Execute against a real `terraform apply` against an integration Azure
  subscription.
- MUST assert resource existence, deployed attribute values, and inter-resource
  relationships post-deployment.
- MUST clean up all provisioned resources using `destroy` after each test run.

A dedicated `tests/` directory MUST contain a separate, self-contained Terraform
configuration (its own `main.tf`, `variables.tf`, `provider.tf`) that
instantiates the module under test. This MUST NOT be shared with or replace the
`examples/` directory.

**Rationale**: Plan tests enable fast, cost-free feedback in every PR; apply
tests provide confidence that the module behaves correctly in a real Azure
environment.

### VI. Policy Compliance Testing (terraform-compliance)

terraform-compliance BDD-style tests MUST be written in the
`compliance/` directory and MUST cover all ALZ policy sets applicable to
resources managed by the module. Coverage MUST include, at minimum:

- Diagnostic settings presence and correct destination
- HTTPS-only / TLS minimum version enforcement
- WAF policy attachment and mode (Prevention for production-equivalent configs)
- Network access restrictions (private endpoints, public network disabled where
  mandated)
- Required tag presence
- SKU and tier restrictions where policy mandates Premium tier

Tests MUST be expressed as Gherkin `feature` files with `Given`/`When`/`Then`
scenarios referencing the Terraform plan JSON. Every applicable ALZ built-in
initiative MUST have at least one corresponding compliance scenario.

**Rationale**: terraform-compliance provides an audit trail demonstrating
governance alignment and catches regressions in policy coverage before
deployment.

### VII. Security Scanning (Snyk IaC)

All Terraform configurations (modules, examples, test fixtures) MUST be scanned
with Snyk IaC scanning before merge. Scans MUST be run:

- In the CI pipeline on every PR and on merges to the default branch.
- Locally via the PowerShell utility scripts before pushing changes.

Critical and High severity findings MUST cause the pipeline to fail. Medium
findings MUST be reviewed and either remediated or have a documented, approved
suppression reason in `.snyk`. Accepted risks MUST be re-reviewed at each major
version bump.

**Rationale**: Snyk IaC catches security misconfigurations (e.g., overly
permissive network rules, disabled audit logging) that Terraform validation
alone does not detect.

### VIII. Documentation, Examples & Changelogs

Every module MUST include:

- **`README.md`** generated and maintained by `terraform-docs` using a
  `.terraform-docs.yml` configuration. The README MUST include: module
  overview, intended use, pre-requisites, links to examples, input/output
  tables, instructions on running utility scripts, and pipeline integration
  notes.
- **`examples/`** directory with at minimum one subdirectory per major
  configuration variant (e.g., `examples/basic/`, `examples/with-waf/`,
  `examples/private-link/`). Each example MUST be independently deployable and
  illustrate a materially different configuration.
- **`CHANGELOG.md`** following Keep a Changelog format. A new entry MUST be
  added for every tagged release detailing Added, Changed, Fixed, and Removed
  items. The changelog MUST be updated as part of the release PR, not
  retroactively.

`terraform-docs` MUST be pinned to a specific version in tooling configuration
and run as part of the CI pipeline; a diff in generated docs MUST fail the
pipeline.

**Rationale**: Reliable, auto-generated documentation reduces stale docs risk
and ensures consumers have accurate information. Changelogs provide auditability
and support consumers in managing upgrade paths.

### IX. CI/CD Pipeline Discipline (Azure DevOps)

All CI/CD pipelines MUST be implemented in Azure DevOps YAML pipelines and MUST
consume UKHO shared pipeline templates wherever available (e.g., UKHO's
standard Terraform template, Snyk scanning template, OIDC authentication
template).

The CI pipeline MUST execute the following stages in order on every PR:

1. `terraform fmt` — fails on diff
2. `tflint` — fails on any error
3. `terraform validate`
4. `terraform-docs` — fails on diff
5. Snyk IaC scan — fails on Critical/High
6. `terraform plan` + Layer 1 (plan) tests
7. terraform-compliance against plan JSON
8. `terraform apply` + Layer 2 (apply) tests (integration subscription)
9. `terraform destroy` (cleanup)

Module releases MUST use semantic versioning (`MAJOR.MINOR.PATCH`) and be
published as Git tags. The release pipeline MUST:

- Require passing CI for the commit being tagged.
- Create a GitHub/ADO release with the CHANGELOG.md entry as release notes.

Utility scripts in `scripts/` MUST be written in PowerShell and MUST provide
a single entry-point script (`scripts/Invoke-CiChecks.ps1`) that runs all
checks locally in the same order as the CI pipeline. Individual scripts for
each check MUST also exist for targeted execution.

**Rationale**: Automation prevents human error in release mechanics; shared
templates enforce organisation-wide security and compliance controls without
duplicating pipeline logic.

## Module Structure Standards

The canonical layout for every Terraform module in this repository is:

```
<module-root>/
├── main.tf              # resource orchestration, locals
├── variables.tf         # all variable declarations with validation
├── outputs.tf           # all outputs
├── versions.tf          # terraform{} and required_providers{}
├── network.tf           # network resources
├── rbac.tf              # role assignments, managed identities
├── diagnostics.tf       # diagnostic settings, monitoring
├── policy.tf            # policy assignments (where module-scoped)
├── README.md            # terraform-docs generated
├── CHANGELOG.md         # Keep a Changelog format
├── .terraform-docs.yml  # terraform-docs configuration
├── .tflint.hcl          # TFLint configuration
├── .snyk                # Snyk accepted risks (approved suppressions only)
│
├── examples/
│   ├── basic/
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   └── <variant>/       # one directory per major config variant
│
├── tests/
│   ├── fixture/         # standalone Terraform consuming the module
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   ├── outputs.tf
│   │   └── provider.tf
│   ├── plan/            # Layer 1: plan-only .tftest.hcl files
│   └── apply/           # Layer 2: apply .tftest.hcl files
│
├── compliance/          # terraform-compliance BDD feature files
│   └── *.feature
│
└── scripts/
    ├── Invoke-CiChecks.ps1      # full pipeline equivalent
    ├── Invoke-TfFmt.ps1
    ├── Invoke-TfLint.ps1
    ├── Invoke-TfValidate.ps1
    ├── Invoke-TfDocs.ps1
    ├── Invoke-SnykScan.ps1
    ├── Invoke-PlanTests.ps1
    ├── Invoke-ApplyTests.ps1
    └── Invoke-ComplianceTests.ps1
```

Deviations from this layout MUST be documented in the module README.md with
rationale.

## Governance

- This constitution supersedes all other written or informal engineering
  practices for Terraform modules in this repository.
- Amendments MUST be proposed as a PR modifying this file. The PR description
  MUST state: the reason for the change, the version bump type and rationale,
  and any affected templates or dependent documents.
- Any amendment that adds or removes a Principle increments the MINOR version.
  Amendments that redefine a Principle's non-negotiable rules increment the
  MAJOR version. Clarifications and wording fixes increment the PATCH version.
- All PRs to this repository MUST include a Constitution Check section in the
  plan or PR description confirming compliance with the active principles.
- Compliance with this constitution is reviewed at every sprint retrospective
  and MUST be assessed before any new module is promoted to a v1.0.0 release.
- The module owner is responsible for ensuring terraform-compliance feature
  files remain aligned with the ALZ policy assignment state in the UKHO
  management group hierarchy, reviewed at minimum quarterly.

**Version**: 1.0.0 | **Ratified**: 2026-03-20 | **Last Amended**: 2026-03-20
