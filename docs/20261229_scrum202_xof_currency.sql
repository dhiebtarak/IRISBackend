-- SCRUM-202: rename the legacy FCFA/FFCA reference currency to XOF.
-- Reference-data change only. Apply after the existing FCFA reference addition.
-- Preserve the currency ID, precision, flags, name, country and every financial FK/amount.
-- Do not edit or rerun the historical FCFA addition after this incremental rename.
SET NOCOUNT ON;
SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRANSACTION;
    IF OBJECT_ID(N'dbo.CURRENCY', N'U') IS NULL
       OR COL_LENGTH(N'dbo.CURRENCY', N'Id_currency') IS NULL
       OR COL_LENGTH(N'dbo.CURRENCY', N'Currency_code') IS NULL
       OR COL_LENGTH(N'dbo.CURRENCY', N'Currency_symbol') IS NULL
        THROW 52020, 'Expected CURRENCY reference schema is missing.', 1;

    DECLARE @lockResult int;
    EXEC @lockResult = sys.sp_getapplock
        @Resource = N'IRIS_CURRENCY_XOF_REFERENCE', @LockMode = N'Exclusive',
        @LockOwner = N'Transaction', @LockTimeout = 15000;
    IF @lockResult < 0 THROW 52021, 'Could not acquire currency reference lock.', 1;

    DECLARE @legacyCount int, @xofCount int;
    SELECT @legacyCount = COUNT(*) FROM dbo.CURRENCY WITH (UPDLOCK, HOLDLOCK)
    WHERE UPPER(LTRIM(RTRIM(Currency_code))) IN (N'FCFA', N'FFCA');
    SELECT @xofCount = COUNT(*) FROM dbo.CURRENCY WITH (UPDLOCK, HOLDLOCK)
    WHERE UPPER(LTRIM(RTRIM(Currency_code))) = N'XOF';
    IF @legacyCount > 1 OR @xofCount > 1
        THROW 52022, 'Duplicate FCFA/FFCA or XOF records require manual review; no IDs were merged.', 1;
    IF @legacyCount = 1 AND @xofCount = 1
        THROW 52023, 'Both legacy CFA and XOF IDs exist. Review their financial references before merging; no data was changed.', 1;
    IF @legacyCount = 0 AND @xofCount = 0
        THROW 52024, 'No legacy CFA or XOF record exists. Apply the approved reference-data prerequisite first.', 1;

    IF @legacyCount = 1
        UPDATE dbo.CURRENCY SET Currency_code = N'XOF', Currency_symbol = N'XOF'
        WHERE UPPER(LTRIM(RTRIM(Currency_code))) IN (N'FCFA', N'FFCA');

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

SELECT Id_currency, Currency_code, Currency_symbol, Name, Decimal_places, Is_default, Is_active, Country
FROM dbo.CURRENCY WHERE UPPER(LTRIM(RTRIM(Currency_code))) = N'XOF';
-- Rollback requires a reviewed new incremental script retaining the same ID.
-- Historical issued documents/payment snapshots are intentionally not rewritten.
