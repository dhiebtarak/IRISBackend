# XOL integration into develop - 29 December 2026

## Review state

Both checkouts were clean on local `develop` before fetching origin. Integration is prepared on `integration/xol-develop-20261229` in each repository, based on the latest fetched `origin/develop`. Both merges use `--no-commit --no-ff`. No commit, push, merge into local develop/testing, application deployment or business-database mutation is authorized or performed by this task. Review `git diff HEAD` for the net change on each integration branch.

| Repository | Fetched develop base | Fetched XOL source | XOL commits absent from develop |
| --- | --- | --- | --- |
| FrontAuthIRIS | `333f9d2e072dd6572d56e5891bba5657ef06c671` | `bc55fd276e50b0b2a4cfbd208d3c7054e064e875` | `fd8e923`, `bc55fd2` |
| IRISBackend | `544e29b5bbdcfc38b24056784e0632e891a03e0c` | `ff9cf4356d16f3b42fb1163b74c6d2c17118ab18` | `ff9cf43` |

The incoming source is `origin/feature/xol-contracts`, not the local feature branch. Source commits were still missing, so an integration merge is necessary. No new screenshot was available in this request; the current develop selection template is the layout reference. Pixel matching to an unavailable screenshot was not claimed.

## Conflict resolutions and preserved behavior

- Keep develop's two family cards, nested three-column treaty choices, sizing, spacing, stepper and Continue layout. Only availability bindings and the unavailable-family hint change.
- Combine both front-office create/detail route families and both back-office read-only treaty routes. Keep facultative overview URLs, proportional closings and pending-change/workspace guards. Include XOL installment follow-up and navigation.
- Use `isTypeAvailable` for type badges, selection, family availability and Continue. Availability requires the backend's `isImplemented` plus a known local form route. Unknown advertised types remain unavailable. Loading/error states cannot navigate with stale data. No frontend availability flag is forced to true.
- Backend reference data already advertises Facultative, Quota Share, Surplus and XOL as implemented. Both corresponding backend service implementations are retained. The protected HTTP reference-data integration check verifies all four advertised types. No reference-data flags or database records are changed for availability.
- Keep develop's facultative component, proportional directory, coverage selection template/state and Select all sections behavior. Keep Main coverage, Account Pairing and existing XOF work. Add XOL's missing style keys without replacing current shared values; preserve the singular error helper used by proportional forms and add XOL conflict guidance.
- Merge contract-list detail routing for all supported types. Quota Share and Surplus open their implemented proportional detail component; XOL opens its XOL component; facultative retains its overview/query convention. Desktop and mobile links share the same decision, and invalid IDs/unknown types remain blocked.
- Preserve separate proportional and XOL binding notifications. Fix the shared notification API projection and the frontend safe-link allowlist, which otherwise rewrite/reject XOL detail links. Existing proportional and facultative routes remain covered by regressions.
- Preserve both database audit histories in AGENTS.md; remove the incoming statement that the proportional audit is unavailable.

## Database prerequisites

The incoming XOL work requires additive schema already documented by existing SQL. The merge resolutions introduce **no additional schema, reference-data or data-backfill requirement**. Do not duplicate or modify the existing migration scripts. They match the fetched XOL source.

1. Existing develop/proportional database prerequisites remain in force: `docs/20261216_session_database_audit.md` and related readiness/inventory documents, plus subsequent develop increments including `docs/20261229_scrum202_xof_currency.sql` if not already applied.
2. XOL baseline: `IRISBackend/Deployment/20261124_xol_phase1.sql` (already present on develop), documented in `docs/xol-phase1-20261124.md`. Reuses CONTRACT and CONTRACT_TREATY_NONPROP; adds terms, installment and reinstatement storage and rate precision. Apply only if its prerequisites/state require it.
3. `docs/20261222_xol_layer_activation.sql`: nullable active-layer FK/index and activation history with contract/layer/previous-layer FKs and supporting indexes. No settlement backfill.
4. `docs/20261222_xol_installment_reminders.sql`: nullable LastReminderAt, ReminderIntervalDays default 15, trusted 1-365 constraint and reminder index. Uses existing NOTIFICATION. No invented historic reminders; the new hosted reminder worker requires this schema before application startup.
5. `docs/20261222_xol_year_end_adjustments.sql`: immutable calculation-history table, decimal precision, layer FK, three checks and unique layer/contract-version index. No historical adjustment or financial backfill.

SHA256 of the three unchanged incoming increments:

| Script | SHA256 |
| --- | --- |
| activation | `9452BFF721E9701A80DE4A47DBB29038E42BED4F570ADBF757527D41CF2EFBE3` |
| reminders | `381CAC57E788CF2F19516B5D1E8E02A2F66E240690FA7B325E57C84F6E4293DA` |
| adjustments | `E5538E41F7DE73E28DAB858C3790E17902F32EECB264B2E2ADC3E1A7D001830D` |

Before a later rollout, a database operator must check the intended environment and its deployment records, back it up and apply only missing increments in order. Run the existing read-only `docs/20261222_xol_readiness.sql` and `docs/20261222_xol_operations_readiness.sql`, and verify adjustment-table columns, trusted checks/FK and unique index as documented in `docs/20261222_xol_year_end_adjustments.md`. Source documents record earlier local-development applications; read-only local-development checks during this task passed for the XOL baseline, operational schema, and adjustment table/checks/FK/unique index. This does not certify the current schema of testing or production or replace a target-specific deployment review. No hosted database was contacted and no deployment was triggered. Regression database writes are confined to uniquely named disposable LocalDB fixtures.

Rollback is application rollback with additive schema/history retained; never delete financial or activation/adjustment history to downgrade. Do not rerun the old FCFA addition after the existing XOF rename. Historical invoices/documents and financial amounts remain unchanged.

## Validation

- Frontend production build: passed; existing initial-bundle warning (1.15 MB versus 900 kB warning budget).
- Contract selection/routing/forms/service/guard regression run: **305 passed in 25 files**. Includes Facultative, Quota Share, Surplus, XOL and aliases, backend-unavailable and unknown types, stale reference states, lazy component resolution, overview routes and desktop/mobile detail links.
- Affected shared workspace and notification regression run: **109 passed in 5 files**. The two new XOL notification-link cases failed before the allowlist fix and pass afterward. Includes finance workspace, front-office layout/workspace and financial service tests. jsdom emits its known document-navigation warning; no test fails.
- Backend initial isolated build: passed, zero errors; existing AutoMapper 16.2.0 NU1903 advisory warnings remain. Isolated output avoids changing a running development server.
- Backend contract/XOL/proportional/reference-data regressions: **199 passed, 0 failed, 0 skipped** (11 minutes 24 seconds). Includes 62 disposable-database workflow cases plus shared contract, coverage, reference-data and calculation checks. With the final four notification checks below, **201 distinct backend cases passed** (203 executions, two repeats). TRX results were checked for all-passing outcomes.
- Backend notification projection and XOL binding regressions after the final fix: **4 passed** (XOL read projection in both workspaces, XOL binding notification, proportional notification mapping and facultative invoice notification mapping). The final backend source compiled successfully as part of this run.
- Final frontend production build: passed. After the final shared-style refinement, **50 XOL/proportional component checks passed again**; these overlap the 414 unique frontend checks above. Static selection-layout classes match develop, and the facultative/proportional components and shared coverage state/template have no net changes from develop. Both Git diffs pass whitespace checks and have no unresolved conflicts. Local review artifacts: `FrontAuthIRIS/tmp/xol-integration/frontend.patch`, `backend.patch`, `diffstat.txt`, build/test logs and backend TRX files under `results/`.

Automated component tests exercise rendered forms and route loaders; no authenticated browser walkthrough or screenshot pixel comparison was performed. Hosted deployment readiness is documentation only, not an applied or verified hosted schema.
