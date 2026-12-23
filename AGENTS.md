# Database deployment tracking

These instructions apply to every feature, bug fix, refactoring, and Jira ticket in this repository.

- Before development, inspect the relevant Git history, staged and unstaged diffs, untracked files, existing SQL scripts, EF mappings/migrations, and available schema evidence. Preserve unrelated work.
- Track database changes as part of the task: tables, columns, precision/nullability/defaults, constraints, indexes, relationships, reference data, persisted JSON contracts, and required data transformations.
- Whenever a task introduces database changes, automatically create or update the corresponding deployment documentation and SQL under the repository-root `docs/` directory (`IRISBackend/docs/`). Do not wait for a reminder.
- Check existing scripts and documentation first. Reference already-covered changes instead of duplicating their SQL. Record prerequisites and deployment order, affected objects/data, verification, and rollback limitations.
- Never modify a script that has already been deployed. Treat existing scripts as immutable when deployment status is unknown. Create a new dated incremental script for any additional change or correction.
- Make deployment scripts explicit, transactional where supported, safely repeatable where practical, and fail clearly on incompatible prerequisites. Include every necessary constraint, index, relationship, reference-data change, and data transformation. Preserve historical financial records and identifiers; ask about unclear business rules before choosing a transformation.
- Verify scripts against an appropriate disposable database or run read-only readiness checks. Clearly distinguish script validation, local database inspection, and actual deployment. Never claim deployment from a successful application build or a matching schema alone.
- Generating scripts does not authorize deployment. Do not automatically apply SQL to shared or production databases, expose secrets/connection strings, or add startup migrations.
- At the end of EVERY task explicitly state whether database changes were required and give the generated SQL script path(s). If no new SQL is required, say so, explain existing coverage when relevant, and link the audit/documentation or existing script.
- If session history or deployment records are incomplete, reconstruct from Git, diffs, documentation, and schema metadata and explicitly report anything that cannot be verified.

The retrospective audit for the session beginning with MCP access and SCRUM-170 is recorded in `docs/20261216_session_database_audit.md`. Its read-only readiness script is `docs/20261216_session_database_readiness.sql`.

Current XOL branch audit and deployment order: `docs/20261222_xol_epic.md`. The earlier proportional audit linked above belongs to another branch and is not currently available in this checkout.
