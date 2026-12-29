# SCRUM-145 year-end adjustments

## Confirmed rules
The user confirmed the formula: max(0, achieved premium * adjustable rate /100 - MDP). Example2150000 *5.26% -96000 =17090. Loading (e.g80/100) is already included in the entered rate and is never applied twice. EPI is snapshotted as context; the latest explicit formula supersedes the older ticket's ambiguous EPI threshold. Amounts are at100% of each layer. Zero outcomes are saved. Monetary results are rounded away from zero to the contract currency precision. Sending to the cedent is optional and is not performed by this workflow.

The user confirmed Front Officer owner and Back Officers can apply adjustments to Bound contracts. Authentication, enabled status, contract ownership/type/current status, layer scope and the current contract version are enforced by the existing serializable XOL mutation helper. A repeated stale request conflicts rather than adding a duplicate. Other roles have no write access.

## Database impact and deployment
New docs/20261222_xol_year_end_adjustments.sql creates XOL_LAYER_ADJUSTMENT with a non-cascading layer FK, unique layer+contract-version index, amount/rate/currency-precision checks and immutable input/result/audit snapshots. No existing table is modified. No historic adjustment is invented and no premium, invoice, reserve, payment, installment or settlement value is rewritten.

Apply earlier phase1, activation and reminder scripts first, then this new script before running the updated application. Existing applied scripts remain unchanged. A rollback must retain this additive table and history. Record the result of applying this new script to local development separately from the earlier operational scripts. The user clarified that development schema should match development code and authorized the local repair; testing and production are not targeted.

## Verification
42 XOL frontend tests passed, including explicit-save/cancellation regression coverage, exact decimal preview parity, positive and zero results, stale-version failures, permission flags and history rendering. Production Angular build passed with the existing bundle warning. Nine focused backend adjustment tests passed, including the supplied17090 example, rate/currency precision, scope/role/version validation, zero/positive history, immutable snapshots and no invoice/notification/installment changes. The new SQL was applied twice after dropping only its new table inside a disposable database, and a real adjustment was then persisted/read using the resulting schema. Existing applied script hashes remain unchanged. Final backend regression and local application results follow below.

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
