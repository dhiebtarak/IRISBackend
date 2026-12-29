-- SCRUM-181..184: READ-ONLY testing-server readiness; no migration or business-data rewrite.
-- Execute explicitly against the intended target using sqlcmd -b -i <this file>.
-- Baseline: IRISBackend/Deployment/20261125_proportional_treaty.sql.
-- Brokerage snapshot prerequisite: IRISBackend/Deployment/20261208_treaty_panel_brokerage.sql.
SET NOCOUNT ON;
IF (SELECT COUNT(*) FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.CONTRACT_TREATY_PROP_QUOTA_SHARE')
 AND name IN (N'Retention_pct',N'Cession_pct') AND TYPE_NAME(system_type_id)=N'decimal'
 AND precision=19 AND scale=8 AND is_nullable=1) <> 2
 THROW 51000, 'Expected Quota Share decimal(19,8) percentage columns are missing or incompatible.', 1;
IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.REMITTANCE_REF')
 AND name=N'ProportionalBrokeragePct' AND TYPE_NAME(system_type_id)=N'decimal' AND precision=19 AND scale=8 AND is_nullable=1)
 THROW 51001, 'Expected brokerage snapshot column is missing. Review the existing 20261208 deployment script.', 1;
IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.PROP_STATEMENT')
 AND name=N'CalculationInputs' AND TYPE_NAME(system_type_id)=N'nvarchar' AND max_length=-1 AND is_nullable=1)
 THROW 51002, 'Expected statement JSON storage is missing. Review the existing proportional baseline.', 1;
SELECT N'PASS' AS TreatyTicketStorageReadiness;
-- Existing inconsistent/incomplete historical terms require review, not an invented blanket backfill.
SELECT COUNT_BIG(*) AS ExistingQuotaShareTermsNeedingRetentionReview
 FROM dbo.CONTRACT_TREATY_PROP_QUOTA_SHARE
 WHERE Cession_pct BETWEEN 0 AND 100 AND (Retention_pct IS NULL OR Retention_pct <> 100-Cession_pct);
