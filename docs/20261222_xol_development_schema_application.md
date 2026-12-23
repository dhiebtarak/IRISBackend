# Local development XOL schema application - 22 December 2026

The user explicitly approved applying both existing incremental scripts to the local development IRIS database. Testing and production were not targeted.

## Applied scripts (in order)

- `docs/20261222_xol_layer_activation.sql`
  - SHA-256: `9452bff721e9701a80de4a47dbb29038e42bed4f570adbf757527d41cf2efbe3`
- `docs/20261222_xol_installment_reminders.sql`
  - SHA-256: `381cac57e788cf2f19516b5d1e8e02a2f66e240690fa7b325e57c84f6e4293da`

These two scripts have now been applied to development. Treat these versions as immutable; create a new incremental SQL file for future changes.

## Verification

- Baseline readiness: PASS (`docs/20261222_xol_readiness.sql`).
- Applied layer activation, then installment reminders: both completed successfully.
- Operational readiness: PASS (`docs/20261222_xol_operations_readiness.sql`).
- Contract count, installment count, sum of installment amounts and count of settled installments were identical before and after application.
- A read-only probe using the actual `ContractRepository.GetXolContractAsync(30)` loaded contract 30 with terms, counterparties, coverages, panels, layers, installments and reinstatements successfully.
- The probe built successfully; existing AutoMapper NU1903 warnings remain.
- This verifies database readiness and the application repository query. An authenticated browser/API request was not exercised.

## Scope

Added CONTRACT_XOL_TERMS.ActiveLayerId and its relationship/index; XOL_LAYER_ACTIVATION history and relationships/indexes; XOL_INSTALLMENT.LastReminderAt and ReminderIntervalDays with default15, check constraint and reminder index. No historical payment, premium or settlement values were rewritten. No application source change or new migration SQL was required for this repair.

Initial epic verification tested these scripts only in disposable databases. This record supersedes the earlier audit statements about their local-development deployment status; testing/production deployment remains unverified and was not performed.

## Approved development application and final verification - 22 December 2026
The first application attempt was blocked by automatic approval review because earlier approval covered only the two operational scripts. No SQL executed in that attempt. The user then explicitly authorized this new script for local development, and it applied successfully. Testing and production were not targeted.

- Applied: docs/20261222_xol_year_end_adjustments.sql
- SHA-256: `e5538e41f7de73e28dab858c3790e17902f32eecb264b2e2adc3e1a7d001830d`
- This SQL version is now applied and immutable. Create a new incremental script for any correction.
- Post-application checks: three trusted/enabled check constraints, trusted/enabled layer foreign key and unique layer+contract-version index all passed.
- Contract count, invoice count, installment count, installment amount total and settled-installment count were identical before and after application.
- Actual updated ContractRepository.GetXolContractAsync(30), including adjustment-history loading, succeeded on development. No dummy adjustment, invoice or notification was inserted into business data for verification.
- All32 XOL backend regressions passed;42 XOL frontend tests passed. Backend and production frontend builds passed with existing AutoMapper NU1903 and initial-bundle warning respectively. Both Git diffs pass whitespace checks.
- Positive/zero adjustment persistence, exact formula, currency rounding, role/ownership/current-status/layer/version guards and immutable snapshots were exercised in disposable databases, including applying the script twice before persisting an adjustment.
- SCRUM-145 transitioned to Termine only after implementation, disposable-database verification and approved development schema synchronization. No application push or shared/testing/production deployment.
