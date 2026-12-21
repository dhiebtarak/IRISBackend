# SCRUM-180 — Premium and Paid losses detail rows

The statement editor supports a small expand/collapse arrow on Premium and Paid losses. Each detail has a description and amount; additional details can be added/removed. The parent amount is the sum of details and becomes read-only while details exist. Collapsing retains the details. Removing all details restores direct entry at zero. An existing direct amount is retained as the first detail amount when opening an editable breakdown. Read-only statements can expand their stored details without editing.

The backend validates descriptions (required, up to 250 characters), amounts (required, signed, up to four decimal places within existing financial limits), supported item codes, and up to 200 details per item. It derives parent totals server-side, overriding any conflicting parent amount. Currency-rounded detail amounts sum to the parent; 100%/signed-share conversion converts the details exactly once using the existing flags. Commission, reserves, loss ratio and financial totals use those parent amounts. Details persist across calculation, Save Draft, submitted saves, reopening and revisions, and appear as literal-text detail rows in Excel exports. Existing pre-closing edit and post-closing correction restrictions remain in effect. Cancel of an unsaved additional statement continues to create no row.

## Database impact

Persisted JSON contract change, with **no schema migration or historical backfill required**:

- Existing `dbo.PROP_STATEMENT.CalculationInputs` nullable `nvarchar(max)` stores an optional `EntryBreakdowns` object with `Premium` and/or `PaidLosses` arrays. Each row has `Description` and `Amount`; amounts use the existing exact decimal-string JSON convention.
- Old records without this field remain valid and retain their direct Premium/PaidLosses amounts. Empty arrays also retain direct amounts. No invented split or labels are backfilled into historical data.
- Existing `Entries` snapshots store the authoritative summed parent amount. Existing revision `PreviousInputs` JSON preserves the old details. `CalculationBreakdown` continues to store calculated totals without duplicating detail metadata.
- No new constraints, indexes, relationships, reference-data records, migration history entries or database objects are needed. No existing SQL script was modified or duplicated.
- This change requires the updated backend DTO, validation, calculation/share conversion and exporter together with the frontend. An old client cannot safely edit new detailed statements because it does not understand the optional metadata; update clients together. Historical closed financial snapshots are never bulk recalculated.

SQL verification path: `docs/20261216_scrum180_statement_details.sql`. This is a new read-only readiness script; it verifies storage and existing JSON shape without creating or updating anything. The existing proportional baseline is `IRISBackend/Deployment/20261125_proportional_treaty.sql`; general prerequisite checks are in `docs/20261216_session_database_readiness.sql`.

Deployment: review/run the read-only SQL against the explicitly selected target, then deploy matching frontend/backend binaries through the normal release process. No SQL data migration is required. No application deployment, push, or business-data rewrite was performed as part of this task. Rolling back binaries must account for detailed statements created after release; older writers do not preserve unfamiliar detail metadata. Keep the new writer or plan compatibility handling before allowing older clients to edit those records.

Verification results are reported with task completion; local schema readiness does not establish deployment status in other environments.

Verified on 16 December 2026: 59 frontend tests passed across the statement dialog, contract component and API service; 22 backend unit/integration checks passed; Angular production build passed; local read-only SQL readiness returned PASS; both repository diff checks passed. Existing warnings: Angular initial bundle budget and backend AutoMapper NU1903 advisories. No browser end-to-end run or deployment was performed.
