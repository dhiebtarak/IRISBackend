# Backend develop → testing conflict resolution — 29 December 2026

Prepared on `release/resolve-develop-testing-20261229`, based on fetched `origin/develop` `a41cf819761c13d2cbf06da9eb5231a923a3df66`, merging fetched `origin/testing` `aea511b6f1c9f6a1ab6a5948374e6283dcbe3428` with `--no-commit --no-ff`. The working tree was clean before starting. No existing work was stashed, discarded or reset. The resolved merge remains uncommitted for review; neither develop nor testing was advanced.

## Conflict decisions

| File | Resolution |
| --- | --- |
| `IRISBackend.Tests/CurrencyDeploymentIntegrationTests.cs` | Retain develop's full test, including the protected reference-data API and availability assertions for Facultative, Quota Share, Surplus and XOL. Extend it to apply the separate-XOF increment twice in its disposable fixture and assert that the API returns both the original FCFA ID and a different XOF ID. Testing's older version omitted the integrated contract assertions; those were not lost. |
| `IRISBackend/IRISBackend.csproj` | Retain develop's framework, dependencies and all existing project settings. Add the new separate-XOF script to build/publish output. Retain the historical rename SQL in test output for existing regression coverage, but set its CopyToPublishDirectory to Never so it is not shipped as a release deployment resource. Historical SQL content is unchanged. |
| `deploy/db/import-reference-data.sh` | Keep its existing Admin validation, original reference IDs, empty-reference-table guard and original import flow. After the historical FCFA addition, use the new separate-XOF increment instead of the rename. The completion message describes both currencies. This remains a fresh-reference bootstrap, not an existing-database upgrade tool. It was syntax-checked only, never executed. |

The integrated application services, controllers, models and Program.cs have no net changes from develop. Testing's `.github/workflows/docker-ci.yml`, Dockerfile, dockerignore and compose configuration are unchanged. The workflow still builds PRs targeting testing without publishing; pushes to testing publish the immutable image and dispatch the existing testing deployment workflow. No workflow, registry push or deployment dispatch was executed by this task.

## Database policy and increment

**Reference-data addition only; no schema change.** New incremental script: `docs/20261229_release_xof_separate_reference.sql`.

SHA256: `EC045B5EA800B10B2E91217FABC0A6E2DB038D27E778E989322C7B28A2B3500F`.

The approved release policy is a separate XOF record. When absent, it inserts one active, non-default, zero-decimal XOF using the database-generated ID; when present with valid precision, it retains the existing XOF row and metadata. FCFA/FFCA IDs, codes, symbols, names, countries, precision, flags, financial references, amounts and historical snapshots are not updated or merged. Duplicate XOF or incompatible precision abort transactionally. The application lock and held range/table access protect the existence check. Repetition inserts nothing.

No old script was modified. `docs/20261229_scrum202_xof_currency.sql` remains a historical rename artifact for regression/audit purposes and is excluded from publish output; do not execute it for this release. The previously prepared consolidated hosted package remains unchanged and defaults to read-only preflight. If its execution is separately approved later, only `ADD_XOF_KEEP_LEGACY` matches this release's policy; its optional rename branch is not approved by this release request. Its existing hosted-preflight/financial-review requirements remain in force.

For an existing database, never run the reference-data importer. Any later, separately authorized XOF addition must target the confirmed database after preflight and backup, and must use the new increment or the approved separate-row policy in the consolidated package. No business database was inspected or modified here. The only SQL executions were isolated currency/deployment test fixtures on uniquely named disposable LocalDB databases. No import or EF migration chain was rerun against development or hosted data.

Rollback guidance: retain XOF if referenced; never delete references or move financial rows back to FCFA. Any removal or metadata correction requires a new reviewed increment. Do not edit an already applied script.

## Verification

- Backend Release build and local publish: passed using isolated output under `FrontAuthIRIS/tmp/release-resolution/`. Dependencies are unchanged. Existing AutoMapper 16.2.0 NU1903 advisory warnings remain.
- Currency/deployment suites: **14 passed, 0 failed, 0 skipped** (the existing historical FCFA/API and rename regressions plus six new release-policy cases).
- Final extended protected API test: **1 passed** on recheck, including separate XOF/FCFA IDs and all four implemented contract types (15 executions, 14 distinct cases overall).
- New release regressions cover separate FCFA/FFCA identity and exact metadata preservation, an unchanged financial FK/four-decimal amount, repeatability, existing XOF metadata/flags, duplicate XOF rejection, and incompatible/missing precision rejection.
- Published output includes `Deployment/20261229_release_xof_separate_reference.sql` and excludes `Deployment/20261229_scrum202_xof_currency.sql`. Historical test output still contains the old script.
- `bash -n deploy/db/import-reference-data.sh`: passed. The importer was not run.
- Workflow/Dockerfile/dockerignore/compose equality against origin/testing: passed. Package references and integrated application implementation preservation against origin/develop: verified.
- Final whitespace/conflict checks: passed; all three Git conflicts are marked resolved. Both branch refs remain unchanged and the merge is uncommitted.

Review with `git diff --cached HEAD`. The merge is deliberately pending, without a commit or push. No hosted validation, Docker image publication, CI execution or deployment is claimed. Logs, TRX results, isolated build/publish directories and a review patch are retained under `FrontAuthIRIS/tmp/release-resolution/`.
