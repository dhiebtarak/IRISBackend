# Develop hosted database upgrade — 29 December 2026

**Prepared and validated on synthetic/export-derived data. Not yet cleared for hosted execution.** No hosted server was accessed. Obtain and review its preflight output and approve the currency policy first. Local development preflight also identified four brokerage snapshots requiring review; they were not changed.

## Deliverable and source

One self-contained file: `IRISBackend/Deployment/20261229_develop_hosted_database_update.sql` (relative to the repository root). It contains the actual DDL, compatibility/data guards, reference-data operations, and verification SQL; no external includes, local paths, SQLCMD substitutions or EF migration replay.

SHA256: `396D883DCAF11005EF78E9E18FDFBDA88EB3E776D553122F98C19FEDDB8F9E5C` (336,830 bytes).

| Repository | Current branch and commit | Reviewed origin/testing ref |
| --- | --- | --- |
| Backend | `develop`, `8d87e84717371a16e24e62f9868959a6deffde76` | `aea511b6f1c9f6a1ab6a5948374e6283dcbe3428` |
| Frontend | `develop`, `f15581d2064d76bd19bdd9698bf757762068a027` | `fe146f3352f46a2496dbc12457f23d402f1ca061` |

Both working trees were clean initially. These are the merged develop commits, superseding the preparation state recorded in `docs/20261229_xol_develop_integration.md`. No branch switch/reset, commit, push, fetch, CI/CD operation, deployment, or testing-branch change was made for this task. Application source and previously deployed SQL remain unchanged.

## Reviewed evidence and coverage

- Supplied `FrontAuthIRIS/01-schema.sql` (28 October export, 49 tables), original reference-data export and `deploy/db/import-{schema,reference-data}.sh`. The export is evidence, not proof of the current live schema. Existing reference IDs, coverage catalog, users, permissions and configured accounts are not reimported or remapped.
- EF migration inventory/diff and relevant schema/data-repair `Up` operations, current IRISBackendContext mappings/partial configurations and AppIdentityContext; offline current-model SQL/metadata (59 application tables, 866 columns). No EF migration files differ between origin/testing and develop. Database initialization was inspected: no startup migration is introduced or executed.
- Earlier standalone prerequisites: `20261103_access_activity.sql`, `20261110_counterparty_contacts.sql`, `20261110_bank_identifier_lengths.sql`, `20261111_swift_bic_free_text.sql`. Nested/overlapping `20261110_test_schema_updates.sql`, `20261111_test_schema_updates.sql` and `20261111_claims_test_schema_updates.sql` were inspected and deduplicated; they are not concatenated/replayed as nested transactions.
- Confirmed hosted Claims deployments: `20261111_claims_workflow.sql`, `20261112_claim_attachments.sql`, `20261119_claim_invoicing_workflow.sql`. Their already-correct columns, links, unique indexes and business rows are retained; equivalent validated relationships/indexes with different names are reused. Missing compatible prerequisites can be added, but conflicts abort without repairing rows.
- XOL: complete `20261124_xol_phase1.sql`, then `docs/20261222_xol_layer_activation.sql`, `docs/20261222_xol_installment_reminders.sql`, `docs/20261222_xol_year_end_adjustments.sql`, corresponding reports and readiness checks. The three December scripts alone are insufficient.
- Proportional: `20261125_proportional_treaty.sql`, `20261208_treaty_panel_brokerage.sql`, the December 16 audit/inventory/readiness and SCRUM-180 reports, and December 18 reports/readiness. Statement years, revisions, corrections, details and display numbering use existing JSON/IDs; they need validation, not a history rewrite.
- Currency: historical `20261116_add_fcfa_currency.sql`, `docs/20261229_scrum202_xof_currency.sql` and reports. Neither is blindly replayed; the consolidated package uses explicit policies below.

## Order, effects and safeguards

The manifest validates 59 application tables, 866 columns, 59 primary keys, 120 non-primary indexes, 158 relationships and 17 checks. It preserves extra legacy tables/columns. The known export+Claims baseline requires 15 extension tables and 32 columns on existing tables, plus seven bank-field widenings and the XOL rate precision change. Already-correct objects are kept; unexpected types/defaults/key/filter/check definitions or disabled/untrusted protections stop execution. Unrecognized equivalent expression spellings may conservatively require metadata review; the file does not overwrite them.

1. Explicit `USE IRISBackend`, database/version/compatibility/collation/ambient-transaction guards, all required filtered-index/computed-column session options, and a default read-only preflight. Requires SQL Server 2017+, compatibility ≥130 and case-insensitive identifiers. It is not an empty-database bootstrap: the 44 core application tables must exist.
2. One transaction, XACT_ABORT, error handling/THROW and deployment application lock. Quiesced table locks protect row counts, identity counters and existing decimal/numeric totals; column compatibility is refreshed under lock. New-column references and DDL execute in independent dynamic compilation scopes inside that same transaction.
3. Add security-audit/contact extensions, widen bank identifiers losslessly, add XOL/proportional terms and history/configuration/statement/reserve/deficit/adjustment structures. Install validated keys/indexes/FKs/checks after all tables/columns exist. Validate duplicates and orphans before the affected constraints. No existing database/table is dropped/recreated or truncated; no sequence is reset.
4. Handle only recognized earlier index/default transitions: active-row receipt/invoice uniqueness; source-aware remittance uniqueness before retiring the exact obsolete two-key index; and the old Unpaired invoice default becoming Unsettled. These changes are transactional, guarded by exact legacy definitions and preserve existing financial/status values. Arbitrary extra indexes are retained. EF-convention-only additional performance indexes are not imposed on the export.
5. Apply only the approved XOF operation. Verify schema, trusted protections, JSON compatibility, original row counts/identity counters and numeric totals before committing. On a repeat with correct schema/reference data, zero persistent actions are applied.

Intentional initializations match reviewed source SQL: missing historical login EventType is derived from Succeeded (LoginSuccessful/LoginFailed); newly added legacy term versions/validation flags start at zero, IsActive at one, ShareBasis at Signed, PremiumBase at Premium and reminder intervals at 15 days. Existing values in already-present columns are not reclassified. No financial amounts, schedules, panels, notification history, issued PDFs, claim snapshots, JSON history or stored statement numbers are recalculated. No administrator, permission or environment-specific bank-account seed is copied from development.

## Explicit currency decision

The top-of-file variables are documented inputs, not SQLCMD variables. Default `@ApplyUpgrade=0` performs preflight only. An approved apply copy sets it to 1 and chooses:

- `@XofAction=N'REVIEW'`: existing normalized XOF with zero decimal places is retained; absence of XOF blocks the upgrade.
- `ADD_XOF_KEEP_LEGACY`: explicitly insert one non-default, active, zero-decimal XOF reference using the database-generated ID; retain FCFA/FFCA rows, all existing IDs/FKs, precision, flags and historical currency strings. Repetition reuses XOF by its stable code. Old-ID bank accounts are not automatically reassigned to the new currency.
- `RENAME_REVIEWED_LEGACY`: explicitly approve one hosted `@ReviewedLegacyCurrencyId` after verifying its business meaning. Only that row's code/symbol become XOF, preserving its ID, other metadata, FKs and static snapshots. Existing contracts that resolve the live currency record will display the new label. This is not an exchange-rate conversion. Generic CFA labels can refer to different currencies; never infer equivalence or the hosted ID from development.

Duplicate normalized aliases/XOF, an invalid reviewed ID, or incompatible XOF precision abort. No IDs are merged, no historical currency FKs are rewritten, and FCFA is never silently replaced.

## Validation and limits

| Environment/check | Result |
| --- | --- |
| Actual hosted/restored hosted database | **Unavailable; not accessed or certified.** Migration history and branch names were not treated as its schema ledger. |
| Separate disposable LocalDB instance | Reconstructed the supplied 49-table export plus the three confirmed Claims scripts; seeded users, currencies, contracts/panels, claims, invoice, remittance, attachment metadata and successful/failed login audits. This is synthetic reconstruction, not a representative restored hosted dataset. |
| Full upgrade + repeat | Passed. Exact projections of all original columns across the 49 baseline tables preserved existing row values and IDs, with the intentional new XOF row excluded from the comparison. Numeric comparisons used decimal parsing. Runtime row/identity/105 numeric-total guards passed on the first application; repeat reported zero persistent actions. |
| Older known schema variants | Legacy receipt/remittance indexes and invoice default upgraded and repeated successfully; original row values remained identical. |
| Explicit-ID currency rename | Passed and repeated; only approved code/symbol changed, with the original ID and every other original value preserved. |
| Seven expected failures | Unapproved currency change, invalid reviewed currency ID, duplicate XOF, incompatible column type, duplicate claim number, orphan/untrusted FK, incompatible check: each returned sqlcmd exit 1, preserved the deliberately supplied conflicting data, and left no partial extension DDL. |
| Current local development | **Read-only preflight only**, ApplyUpgrade=0; no column-plan blockers. Canonical collection-note review=0, open-closing-sign review=0, legacy brokerage snapshot review=4. No upgrade or repair was executed there. |

The file does not replay the old closing-sign/brokerage financial repair migrations. Their heuristic candidates are reported and block apply pending review; a candidate is not proof a historical snapshot is incorrect. Existing invoice payment projections use persisted allocations, so old recovery-status values are not bulk rewritten. Unknown hosted definitions, missing core/reference data, size/locking behavior on real volumes, and target-specific historical candidates remain unresolved until hosted preflight is returned. A legitimate historical exception needs an explicit reviewed preservation decision, not a blanket bypass or recalculation.

Detailed local-only validation artifacts are under `FrontAuthIRIS/tmp/hosted-update/`: fixture/schema snapshots, positive/repeat logs, `failure-results.json`, legacy/rename logs and `local-development-preflight.log`. No application build was required for this SQL/documentation-only task; the merged applications were manually verified by the requester. Synthetic test failures during package development were corrected before the final validation matrix above.

## Operator procedure and recovery

1. Prevent concurrent deployments/CI jobs. First run the delivered file **unchanged** in a fresh connection with a controlled deployment account: `sqlcmd -S <server> -U <deployment-login> -d IRISBackend -I -b -f 65001 -y 0 -w 65535 -i 20261229_develop_hosted_database_update.sql -o preflight.log`. Supply credentials securely (for example SQLCMDPASSWORD); never embed them in the file or report. Return the entire log for schema, currency and historical-data review. Review reference-catalog/account/permission row counts too; this is not a reference-data bootstrap.
2. After review, schedule an outage, stop API instances, workers and all application writes, and verify no concurrent deployment/writer remains. Take a full COPY_ONLY/CHECKSUM backup to a unique file; run RESTORE VERIFYONLY WITH CHECKSUM and preferably prove an isolated restore. Copy the backup **outside the database container** into independent storage, verify the copied file, and retain credentials needed for recovery. A backup inside the container alone is insufficient.
3. Record the delivered hash. Prepare a separately reviewed execution copy with ApplyUpgrade=1 and the approved XOF policy/hosted ID; record its distinct hash and approvals. Do not edit deployed scripts. Run that copy with the same `sqlcmd -I -b -f 65001 -y 0 -w 65535` flags, capture output/exit code, and stop on any error. Do not use a severity threshold that hides compilation errors. No other SQL file is required.
4. Expected success: `UPGRADE_COMMITTED_SCHEMA_AND_PRESERVATION_PASS`, an action ledger, preservation counts, `RequiredApplicationTablesVerified=59`, and the reviewed currency rows. A repeat should report `PersistentActionsApplied=0`. Preflight instead ends `PREFLIGHT_ONLY_NO_PERSISTED_CHANGES`; it is not deployment success. A transactional failure reports `UPGRADE_FAILED_TRANSACTION_ROLLED_BACK` and rethrows; pre-transaction guards fail without persistent changes. Return unexpected results rather than repair/delete conflicting rows.
5. Verify application-specific references, trusted protections, counts/totals and sample existing records, then deploy the compatible backend/frontend images. Do not start the XOL/proportional reminder workers before schema verification: they may immediately catch up notifications. Perform functional smoke checks before reopening writes.

On failure keep writes stopped and inspect the captured error/object context. Do not drop additive history to downgrade. If reverting images, retain additive schema and audit/financial history and review any initialized fields or deliberately retired legacy indexes. If restoring a verified backup is necessary, stop all writers, obtain an outage/recovery decision, restore and verify before reopening. **Restoration loses all writes after that backup**, including user/security/financial changes and notifications; plan retention/reconciliation accordingly. This package performs no backup, restore, application rollout or hosted mutation automatically.
