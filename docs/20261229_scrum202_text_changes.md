# SCRUM-202 text changes - 29 December 2026

## Scope and branch limitation

Both repositories remain on `feature/prop-contracts`, as explicitly requested. Jira description and comments were read; no comments or separate acceptance-criteria field were present. The seven description items are the acceptance checklist.

| Item | Result |
| --- | --- |
| 1. Primary coverage becomes main coverage | Shared coverage selector badge, action, validation and hint updated; facultative snapshot label updated. Internal API field names are preserved. |
| 2. MDP expanded to Minimum Deposit Premium | Pending: XOL frontend absent from this branch. |
| 3. Number of hours becomes event period (hrs) | Pending: XOL frontend absent from this branch. |
| 4. Definitions under loading and cash loss clause | Pending: XOL frontend absent from this branch. |
| 5. Reinstatement wording uses pro-rata | Pending: XOL frontend absent from this branch. |
| 6. Receipt Pairing becomes Account Pairing | Back Officer navigation, page title and module description updated. Existing URLs and API identifiers preserved. |
| 7. FFCA/FCFA becomes XOF | Incremental reference-data script prepared, packaged and added after the historic addition in the fresh-reference import workflow. Frontend API fixture uses XOF with zero decimal places. Local deployment requires separate explicit authorization. |

No XOL branch was switched, merged or cherry-picked. SCRUM-202 stays **À faire** because items 2-5 cannot be completed on this branch. No push or deployment was performed.

## Database impact and deployment

Reference-data change only; no schema, model, constraint, index or relationship changes are required. New script: `docs/20261229_scrum202_xof_currency.sql`.

Read-only inspection of the local development database found one FCFA record (ID 10), symbol FCFA, zero decimal places, active and not default; no XOF record. The increment renames the existing FCFA/FFCA code and symbol to XOF in place. It preserves the ID, name, country, precision, flags, all foreign keys, financial amounts and historical document/payment snapshots. Existing canonical XOF is a no-op. Ambiguous duplicates, coexistence of legacy and XOF IDs, or a missing prerequisite abort without merging records.

Deployment order for a fresh reference import: original reference export, immutable `IRISBackend/Deployment/20261116_add_fcfa_currency.sql`, then this increment. For an existing database with legacy FCFA, run only the new increment. Never rerun the historical addition after the rename, because it would recreate FCFA. Do not rerun the full fresh-import workflow on an existing financial database.

The new script uses a transaction, XACT_ABORT, locking and an application lock and can be repeated. Before applying to another environment, verify its legacy/XOF rows and take the normal database backup. After applying, verify the original ID has code/symbol XOF, no legacy alias remains, and financial references and amounts are unchanged. Existing issued documents remain unchanged. Rollback requires a new reviewed increment that restores the prior code/symbol on the same ID; do not edit this increment after deployment.

Script SHA256: `35E64926F405308937037E62BBC4C29E55131DD4C1A3F86C6012A9F304EF928D`.

Deployment state: **not applied to local development, testing or production**. Only disposable test databases may be written by the regression checks.

## Verification

- `npm.cmd run build`: passed; initial bundle warning (1.14 MB versus 900 kB budget).
- Focused Angular suites: 122 passed, 4 failed out of 126. Facultative-information and proportional-contract suites passed. The four financial-workspace failures concern invoice/Avoir button counts and remittance text, and reproduce with the original Receipt Pairing title (57 passed, the same 4 failed); they are unrelated to the label change. The initial sandbox read restriction was resolved by rerunning with appropriate filesystem access.
- Backend build and deployment regression suite: passed, 8/8 tests (7 new cases plus the existing historical FCFA/API integration test), using isolated build output and disposable LocalDB databases. Existing AutoMapper NU1903 package-advisory warnings remain. Local deployment approval requested after successful verification; no development database writes were made.
- `bash -n deploy/db/import-reference-data.sh`: passed; importer was not executed.
- `git diff --check`: passed in both repositories.

The backend regression suite covers the old immutable FCFA addition and the new rename: both alias spellings, repeatability, active/inactive visibility, unchanged metadata/IDs, an exact four-decimal financial amount with a foreign key, existing-XOF no-op and collision/missing-prerequisite failures. Initial fixture precision was corrected to insert the exact decimal literal before rerunning; application SQL was unchanged.
