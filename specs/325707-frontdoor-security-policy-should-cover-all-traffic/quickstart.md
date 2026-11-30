# Quickstart: Profile-level WAF coverage (module repo)

**Feature**: `325707-frontdoor-security-policy-should-cover-all-traffic`

## Prerequisites

- Terraform ≥ 1.7 (verified with 1.17.2), PowerShell 7.4+
- `az login` to the Front Door dev subscription (needed locally for compliance plan generation; see research R6)
- terraform-compliance (CI installs it; locally use `.venv` or PATH)

## Validate release 1 locally

```powershell
# from repo root
./scripts/Invoke-TfFmt.ps1      -TerraformDir modules/
./scripts/Invoke-TfLint.ps1     -TerraformDir modules/
./scripts/Invoke-TfValidate.ps1 -ModulesDir   modules/
./scripts/Invoke-TfDocs.ps1     -ModulesDir   modules/

# new: plan tests (no credentials needed)
./scripts/Invoke-PlanTests.ps1

# compliance: run via the PR pipeline (OIDC). Invoke-TfCompliance.ps1 can't plan locally,
# because it injects synthetic credentials unless ARM_CLIENT_ID/OIDC/MSI is set (research R6).
# Local equivalent for the new suite (CLI auth; terraform-compliance through uv-managed Python):
$env:ARM_USE_CLI = 'true'; $sub = az account show --query id -o tsv
$fx = 'modules/front-door-platform/compliance/fixture'
terraform -chdir="$fx" init -input=false
terraform -chdir="$fx" plan -var-file="../compliance.tfvars" -var "subscription_id=$sub" -out=tfplan
terraform -chdir="$fx" show -json tfplan | Out-File "$fx/tfplan.json" -Encoding utf8
uvx --python 3.11 terraform-compliance -p "$fx/tfplan.json" -f modules/front-door-platform/compliance/profile_level_waf   # expect PASS
terraform -chdir="$fx" plan -var-file="../compliance.tfvars" -var "subscription_id=$sub" -target="module.platform.azurerm_cdn_frontdoor_firewall_policy.this" -out=tfplan-negative
terraform -chdir="$fx" show -json tfplan-negative | Out-File "$fx/tfplan-negative.json" -Encoding utf8
uvx --python 3.11 terraform-compliance -p "$fx/tfplan-negative.json" -f modules/front-door-platform/compliance/profile_level_waf   # expect FAIL
Remove-Item "$fx/tfplan*"
```

Expected:
- Plan tests: `security_policy.tftest.hcl` passes, with exactly one profile-level policy that references the WAF policy and profile.
- Compliance: `front-door-platform/profile_level_waf` **PASS**, and the negative self-test reports the suite **FAILED as expected** on the `-target` plan without the azapi resource.
- The fixture plan shows `module.platform.azapi_resource.waf_profile_security_policy will be created`, with `isProfileLevel = true`.

## Validate release 2 locally

The same commands. Additionally:
- The fixture plan contains **no** `azurerm_cdn_frontdoor_security_policy`.
- `profile_level_waf/no_endpoint_security_policy.feature` passes.

## Consumer upgrade (summary; full steps in `UKHO/alz-front-door` quickstart)

1. Add `azapi` to `required_providers` and add `provider "azapi" {}`.
2. Pin release 1 → plan shows **1 to add, 0 to destroy** → apply dev → verify → apply live → verify.
3. After release 2 is tagged, pin it → plan shows **N to destroy** (endpoint policies only) → apply dev → verify → apply live → verify.

Verify with:

```powershell
az afd security-policy list --profile-name <profile> --resource-group <rg> -o table
az rest --method get --url "https://management.azure.com/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Cdn/profiles/<profile>/securityPolicies?api-version=2026-07-01" --query "value[].{name:name, profileLevel:properties.parameters.isProfileLevel, waf:properties.parameters.wafPolicy.id}"
```
