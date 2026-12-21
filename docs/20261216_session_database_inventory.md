# Working-tree audit inventory - 16 December 2026

Current tracked changes and untracked files inspected for database impact. This is a working-tree inventory, not an attribution of all files to this session. Git HEAD predates the session in both repositories. Existing deployment scripts are listed with hashes to identify the unchanged canonical SQL.

## IRISBackend

```text
 M IRISBackend.Tests/CoverageSelectionServiceTests.cs
 M IRISBackend.Tests/FacultativeContractServiceTests.cs
 M IRISBackend.Tests/ProportionalCalculationTests.cs
 M IRISBackend.Tests/ProportionalIntegrationTests.cs
 M IRISBackend/Controllers/ContractsController.Proportional.cs
 M IRISBackend/Controllers/CoverageCatalogController.cs
 M IRISBackend/DTOs/FinancialWorkflowDtos.cs
 M IRISBackend/DTOs/ProportionalDtos.cs
 M IRISBackend/Models/Contract.Proportional.cs
 M IRISBackend/Models/IRISBackendContext.Proportional.cs
 M IRISBackend/Program.cs
 M IRISBackend/Repositories/ProportionalRepository.cs
 M IRISBackend/Services/CoverageSelectionService.cs
 M IRISBackend/Services/FinancialWorkflowService.cs
 M IRISBackend/Services/ICoverageSelectionService.cs
 M IRISBackend/Services/Proportional/ProportionalCalculations.cs
 M IRISBackend/Services/Proportional/ProportionalPanelCalculations.cs
 M IRISBackend/Services/Proportional/ReserveCalculationService.cs
 M IRISBackend/Services/Proportional/StatementCalculationService.cs
 M IRISBackend/Services/ProportionalContractService.Statements.cs
 M IRISBackend/Services/ProportionalContractService.cs
 M IRISBackend/Services/XolContractService.cs
 M IRISBackend/Validators/ProportionalValidators.cs
?? AGENTS.md
?? IRISBackend.Tests/CoverageCatalogHttpAuthorizationTests.cs
?? IRISBackend.Tests/ProportionalAdditionalDraftTests.cs
?? IRISBackend.Tests/ProportionalDueNotificationTests.cs
?? IRISBackend.Tests/ProportionalStatementDeletionTests.cs
?? IRISBackend.Tests/ProportionalStatementNumberingTests.cs
?? IRISBackend.Tests/StatementExcelExportTests.cs
?? IRISBackend.Tests/StatementFrequencyDelayTests.cs
?? IRISBackend/Controllers/ContractsController.ProportionalAdditionalDraft.cs
?? IRISBackend/Controllers/ContractsController.ProportionalDelete.cs
?? IRISBackend/Controllers/ContractsController.ProportionalExport.cs
?? IRISBackend/Deployment/20261208_treaty_panel_brokerage.sql
?? IRISBackend/Services/Proportional/ProportionalPanelOverviewCalculator.cs
?? IRISBackend/Services/Proportional/ProportionalStatementDeletion.cs
?? IRISBackend/Services/Proportional/ProportionalStatementNumbering.cs
?? IRISBackend/Services/Proportional/StatementEntryShareConverter.cs
?? IRISBackend/Services/Proportional/StatementExcelExporter.cs
?? IRISBackend/Services/Proportional/StatementRevisionService.cs
?? IRISBackend/Services/ProportionalContractService.AdditionalDraft.cs
?? IRISBackend/Services/ProportionalContractService.DeleteStatement.cs
?? IRISBackend/Services/ProportionalContractService.Export.cs
?? IRISBackend/Services/ProportionalStatementDueNotificationService.cs
?? docs/20261216_session_database_audit.md
?? docs/20261216_session_database_readiness.sql
```

## FrontAuthIRIS

```text
 M src/app/app.config.ts
 M src/app/contracts/contract-type-selection/contract-type-selection.component.html
 M src/app/contracts/contract-type-selection/contract-type-selection.component.spec.ts
 M src/app/contracts/contract-type-selection/contract-type-selection.component.ts
 M src/app/contracts/proportional/proportional-config-dialog.component.ts
 M src/app/contracts/proportional/proportional-contract.component.html
 M src/app/contracts/proportional/proportional-contract.component.spec.ts
 M src/app/contracts/proportional/proportional-contract.component.ts
 M src/app/contracts/proportional/proportional-dialogs.spec.ts
 M src/app/contracts/proportional/proportional-follow-up.component.ts
 M src/app/contracts/proportional/proportional-statement-dialog.component.ts
 M src/app/contracts/shared/contract-coverage-selector.html
 M src/app/contracts/shared/contract-panel-dialog.component.ts
 M src/app/contracts/shared/contract-reference-state.ts
 M src/app/contracts/shared/contract-style.directive.ts
 M src/app/contracts/shared/service-error.ts
 M src/app/shared/components/notification-bell/notification-bell.component.html
 M src/app/shared/components/notification-bell/notification-bell.component.spec.ts
 M src/app/shared/components/notification-bell/notification-bell.component.ts
 M src/app/shared/models/financial-workflow.model.ts
 M src/app/shared/models/proportional.model.ts
 M src/app/shared/services/proportional.service.ts
 M src/styles.css
?? session-mcp-tools.md
?? src/app/contracts/proportional/proportional-statement-number.spec.ts
?? src/app/contracts/proportional/proportional-statement-number.ts
?? src/app/contracts/shared/contract-number.directive.spec.ts
?? src/app/contracts/shared/contract-number.directive.ts
?? src/app/contracts/shared/contract-number.ts
?? src/app/contracts/shared/contract-panel-dialog.component.spec.ts
?? src/app/shared/services/date-input-guard.service.spec.ts
?? src/app/shared/services/date-input-guard.service.ts
?? src/app/shared/services/proportional.service.spec.ts
```

## Canonical SQL SHA256

- IRISBackend/Deployment/20261125_proportional_treaty.sql: e01e9f968096c27f61b63a2d6afb6d6e6198b6aa2524a020c2858b3d679952ca
- IRISBackend/Deployment/20261208_treaty_panel_brokerage.sql: b95f219b48db6f3dc113cc561ed12e3e984e04e1450475f94a27b97d393526e4
