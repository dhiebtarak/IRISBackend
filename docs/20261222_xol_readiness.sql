-- Read-only XOL baseline verification. Run explicitly against the intended target with sqlcmd -b.
-- No USE statement, DDL or business-data changes.
-- Missing baseline: review IRISBackend/Deployment/20261124_xol_phase1.sql.
SET NOCOUNT ON;
IF OBJECT_ID(N'dbo.CONTRACT_XOL_TERMS', N'U') IS NULL
 OR OBJECT_ID(N'dbo.CONTRACT_TREATY_NONPROP', N'U') IS NULL
 OR OBJECT_ID(N'dbo.XOL_INSTALLMENT', N'U') IS NULL
 OR OBJECT_ID(N'dbo.XOL_REINSTATEMENT', N'U') IS NULL
 THROW 51000, 'Expected XOL baseline table is missing.', 1;
IF NOT EXISTS (SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.CONTRACT_TREATY_NONPROP')
 AND name=N'Adjustable_premium_rate_pct' AND TYPE_NAME(system_type_id)=N'decimal' AND precision=19 AND scale=8)
 THROW 51001, 'Expected XOL rate precision is missing or incompatible.', 1;
IF EXISTS (SELECT 1 FROM sys.foreign_keys WHERE parent_object_id IN (OBJECT_ID(N'dbo.XOL_INSTALLMENT'),OBJECT_ID(N'dbo.XOL_REINSTATEMENT'),OBJECT_ID(N'dbo.CONTRACT_XOL_TERMS')) AND (is_disabled=1 OR is_not_trusted=1))
 THROW 51002, 'An XOL relationship is disabled or untrusted.', 1;
SELECT N'PASS' AS XolBaselineReadiness;
