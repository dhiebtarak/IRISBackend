-- SCRUM-180: optional Premium/PaidLosses detail rows in PROP_STATEMENT.CalculationInputs.
-- This is READ-ONLY deployment verification, not a schema/data migration.
-- New application JSON property: EntryBreakdowns = { Premium: [{Description, Amount}],
-- PaidLosses: [{Description, Amount}] }. Missing/empty details retain direct parent amounts.
-- Existing nvarchar(max) storage suffices: no new table/column/key/index/FK/reference data.
-- No historical financial amounts, JSON documents or revision snapshots are rewritten.
-- Execute with sqlcmd -b against the explicitly selected target database.
SET NOCOUNT ON;

IF NOT EXISTS (SELECT 1 FROM sys.columns
 WHERE object_id = OBJECT_ID(N'dbo.PROP_STATEMENT') AND name = N'CalculationInputs'
 AND TYPE_NAME(system_type_id) = N'nvarchar' AND max_length = -1 AND is_nullable = 1)
 THROW 51000, 'Expected nullable PROP_STATEMENT.CalculationInputs nvarchar(max) is missing. Review the existing proportional baseline.', 1;

IF EXISTS (SELECT 1 FROM dbo.PROP_STATEMENT
 WHERE CalculationInputs IS NOT NULL AND ISJSON(CalculationInputs) <> 1)
 THROW 51001, 'Existing statement input JSON is invalid; review affected records separately. No records were changed.', 1;

IF EXISTS (SELECT 1 FROM dbo.PROP_STATEMENT s
 CROSS APPLY OPENJSON(s.CalculationInputs, '$.EntryBreakdowns') detail
 WHERE detail.[key] NOT IN (N'Premium', N'PaidLosses') OR detail.[type] <> 4)
 THROW 51002, 'Existing EntryBreakdowns contains unsupported items or non-array values. Review without rewriting historical statements.', 1;

SELECT N'PASS' AS StatementDetailStorageReadiness;
SELECT COUNT_BIG(*) AS StatementsWithDetailMetadata
 FROM dbo.PROP_STATEMENT WHERE JSON_QUERY(CalculationInputs, '$.EntryBreakdowns') IS NOT NULL;
