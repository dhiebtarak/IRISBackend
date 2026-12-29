-- Additive snapshot of the officer-entered treaty panel brokerage. Back up and verify the intended database before applying.
SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF OBJECT_ID(N'dbo.REMITTANCE_REF',N'U') IS NULL THROW 51000,'Expected IRIS remittance table is missing.',1;
IF COL_LENGTH(N'dbo.REMITTANCE_REF',N'ProportionalBrokeragePct') IS NULL
 ALTER TABLE dbo.REMITTANCE_REF ADD ProportionalBrokeragePct decimal(19,8) NULL;
COMMIT TRANSACTION;
