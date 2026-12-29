-- Release policy: XOF is a distinct reference; FCFA/FFCA and every existing reference stay unchanged.
-- New incremental script: do NOT alter or replay the historical FCFA-to-XOF rename.
-- Explicit operator execution only for existing databases; importer is for empty reference tables only.
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF @@TRANCOUNT<>0 THROW 52120,'Run the separate-XOF increment outside another transaction.',1;
BEGIN TRY
 BEGIN TRANSACTION;
 IF OBJECT_ID(N'dbo.CURRENCY',N'U') IS NULL
  OR COL_LENGTH(N'dbo.CURRENCY',N'Id_currency') IS NULL
  OR COL_LENGTH(N'dbo.CURRENCY',N'Currency_code') IS NULL
  OR COL_LENGTH(N'dbo.CURRENCY',N'Currency_symbol') IS NULL
  OR COL_LENGTH(N'dbo.CURRENCY',N'Decimal_places') IS NULL
  THROW 52121,'Expected CURRENCY schema is missing.',1;
 DECLARE @lockResult int;
 EXEC @lockResult=sys.sp_getapplock @Resource=N'IRIS_CURRENCY_XOF_REFERENCE',@LockMode=N'Exclusive',@LockOwner=N'Transaction',@LockTimeout=15000;
 IF @lockResult<0 THROW 52122,'Could not acquire currency-reference lock.',1;
 DECLARE @count int;
 SELECT @count=COUNT(*) FROM dbo.CURRENCY WITH(UPDLOCK,HOLDLOCK)
 WHERE UPPER(LTRIM(RTRIM(Currency_code)))=N'XOF';
 IF @count>1 THROW 52123,'Duplicate XOF references require review; no IDs were merged.',1;
 IF @count=1 AND EXISTS(SELECT 1 FROM dbo.CURRENCY WHERE UPPER(LTRIM(RTRIM(Currency_code)))=N'XOF' AND (Decimal_places IS NULL OR Decimal_places<>0))
  THROW 52124,'Existing XOF precision is incompatible; no reference was changed.',1;
 IF @count=0
  INSERT dbo.CURRENCY(Currency_code,Currency_symbol,Name,Decimal_places,Is_default,Is_active,Country)
  VALUES(N'XOF',N'XOF',N'West African CFA franc',0,0,1,N'West Africa');
 COMMIT TRANSACTION;
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
 THROW;
END CATCH;
-- Existing XOF metadata is retained on repetition. No updates, deletes, ID merges or FX conversion.
-- Rollback application with the reference retained if used; removal requires a separately reviewed increment.
SELECT Id_currency,Currency_code,Currency_symbol,Name,Decimal_places,Is_default,Is_active,Country
FROM dbo.CURRENCY WHERE UPPER(LTRIM(RTRIM(Currency_code))) IN(N'XOF',N'FCFA',N'FFCA');
