-- Read-only readiness verification for the 2026-12-14 through 2026-12-16 session.
-- Execute against the explicitly selected target database (sqlcmd -b -i <this file>).
-- No USE statement, DDL, business-data writes, repair, or automatic migration.
-- See 20261216_session_database_audit.md for canonical deployment scripts.
SET NOCOUNT ON;

IF OBJECT_ID(N'dbo.PROP_FREQUENCY', N'U') IS NULL
 OR OBJECT_ID(N'dbo.PROP_RESERVE_CONFIG', N'U') IS NULL
 OR OBJECT_ID(N'dbo.PROP_STATEMENT', N'U') IS NULL
 OR OBJECT_ID(N'dbo.PROP_STATEMENT_ENTRY', N'U') IS NULL
 OR OBJECT_ID(N'dbo.PROP_RETAINED_RESERVE', N'U') IS NULL
 OR OBJECT_ID(N'dbo.PROP_RESERVE_RELEASE', N'U') IS NULL
 OR OBJECT_ID(N'dbo.PROP_DEFICIT', N'U') IS NULL
 OR OBJECT_ID(N'dbo.PROP_DEFICIT_USE', N'U') IS NULL
 OR OBJECT_ID(N'dbo.REMITTANCE_REF', N'U') IS NULL
 OR OBJECT_ID(N'dbo.NOTIFICATION', N'U') IS NULL
 THROW 51000, 'Missing baseline table. Review the existing proportional/notification deployment scripts.', 1;

IF NOT EXISTS (
 SELECT 1 FROM sys.columns
 WHERE object_id = OBJECT_ID(N'dbo.REMITTANCE_REF') AND name = N'ProportionalBrokeragePct'
 AND TYPE_NAME(system_type_id) = N'decimal' AND precision = 19 AND scale = 8 AND is_nullable = 1
)
 THROW 51001, 'Brokerage snapshot column missing or incompatible. Review Deployment/20261208_treaty_panel_brokerage.sql.', 1;

IF (SELECT COUNT(*) FROM sys.columns
 WHERE object_id = OBJECT_ID(N'dbo.PROP_STATEMENT')
 AND name IN (N'CalculationInputs', N'CalculationBreakdown')
 AND TYPE_NAME(system_type_id) = N'nvarchar' AND max_length = -1 AND is_nullable = 1) <> 2
 THROW 51002, 'Statement JSON storage is incompatible with the existing proportional baseline.', 1;

IF EXISTS (
 SELECT 1 FROM (VALUES
 (N'PROP_STATEMENT', N'IX_PROP_STATEMENT_PropId_Number', N'PropId,Number'),
 (N'PROP_RETAINED_RESERVE', N'IX_PROP_RETAINED_RESERVE_StatementId_Kind', N'StatementId,Kind'),
 (N'PROP_DEFICIT', N'IX_PROP_DEFICIT_OriginStatementId', N'OriginStatementId'),
 (N'PROP_DEFICIT_USE', N'IX_PROP_DEFICIT_USE_DeficitId_StatementId', N'DeficitId,StatementId'),
 (N'REMITTANCE_REF', N'UX_PROP_CLOSING_statement_panel', N'ProportionalStatementId,Id_panel')
 ) expected(TableName, IndexName, KeyColumns)
 WHERE NOT EXISTS (
  SELECT 1 FROM sys.indexes i
  WHERE i.object_id = OBJECT_ID(N'dbo.' + expected.TableName) AND i.name = expected.IndexName
  AND i.is_unique = 1 AND i.is_disabled = 0
  AND (SELECT STRING_AGG(CONVERT(nvarchar(max), c.name), N',') WITHIN GROUP (ORDER BY ic.key_ordinal)
       FROM sys.index_columns ic JOIN sys.columns c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
       WHERE ic.object_id = i.object_id AND ic.index_id = i.index_id AND ic.key_ordinal > 0) = expected.KeyColumns
  AND (expected.TableName <> N'REMITTANCE_REF' OR
       REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(LOWER(i.filter_definition), N' ', N''), N'[', N''), N']', N''), N'(', N''), N')', N''), CHAR(9), N'')
       = N'proportionalstatementidisnotnullandis_active=1')
 )
)
 THROW 51003, 'A baseline financial unique index is missing, disabled or incompatible.', 1;

IF EXISTS (
 SELECT 1 FROM (VALUES
 (N'PROP_FREQUENCY', N'CONTRACT_TREATY_PROP'),
 (N'PROP_RESERVE_CONFIG', N'CONTRACT_TREATY_PROP'),
 (N'PROP_STATEMENT', N'CONTRACT_TREATY_PROP'),
 (N'PROP_STATEMENT_ENTRY', N'PROP_STATEMENT'),
 (N'PROP_RETAINED_RESERVE', N'PROP_STATEMENT'),
 (N'PROP_RESERVE_RELEASE', N'PROP_STATEMENT'),
 (N'PROP_RESERVE_RELEASE', N'PROP_RETAINED_RESERVE'),
 (N'PROP_DEFICIT', N'CONTRACT_TREATY_PROP'),
 (N'PROP_DEFICIT', N'PROP_STATEMENT'),
 (N'PROP_DEFICIT_USE', N'PROP_STATEMENT'),
 (N'PROP_DEFICIT_USE', N'PROP_DEFICIT'),
 (N'REMITTANCE_REF', N'PROP_STATEMENT')
 ) expected(ChildTable, ParentTable)
 WHERE NOT EXISTS (
  SELECT 1 FROM sys.foreign_keys fk
  WHERE fk.parent_object_id = OBJECT_ID(N'dbo.' + expected.ChildTable)
  AND fk.referenced_object_id = OBJECT_ID(N'dbo.' + expected.ParentTable)
  AND fk.is_disabled = 0 AND fk.is_not_trusted = 0
  AND fk.delete_referential_action = CASE WHEN expected.ChildTable = N'PROP_STATEMENT_ENTRY' THEN 1 ELSE 0 END
 )
)
 THROW 51004, 'A baseline proportional relationship is missing, untrusted, disabled or has incompatible cascade behavior.', 1;

IF (SELECT COUNT(*) FROM sys.columns WHERE object_id = OBJECT_ID(N'dbo.NOTIFICATION')
 AND name IN (N'notification_type', N'entity_type') AND TYPE_NAME(system_type_id) = N'nvarchar'
 AND (max_length >= 128 OR max_length = -1)) <> 2
 THROW 51005, 'Notification type/entity columns cannot store the new alert discriminator values.', 1;

SELECT N'PASS' AS SchemaReadiness;
-- Review-only diagnostics. Historical snapshots are deliberately not rewritten.
SELECT COUNT_BIG(*) AS StatementsWithInvalidInputJson
 FROM dbo.PROP_STATEMENT WHERE CalculationInputs IS NOT NULL AND ISJSON(CalculationInputs) <> 1;
SELECT COUNT_BIG(*) AS HistoricalClosingsWithoutBrokerageRateSnapshot
 FROM dbo.REMITTANCE_REF WHERE ProportionalStatementId IS NOT NULL AND ProportionalBrokeragePct IS NULL;
SELECT COUNT_BIG(*) AS FrequencyConfigurationsUsingWeeks
 FROM dbo.PROP_FREQUENCY WHERE StatementDelayUnit = N'Weeks' OR SettlementDelayUnit = N'Weeks';
