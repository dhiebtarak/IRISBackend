-- SCRUM-145. New incremental script; leave previously applied scripts unchanged.
-- Apply after phase1, 20261222_xol_layer_activation.sql and 20261222_xol_installment_reminders.sql, before new application.
-- Append-only calculation snapshots at 100% of the layer. No historical adjustment/financial backfill.
SET XACT_ABORT ON;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @r int;
 EXEC @r=sys.sp_getapplock @Resource=N'IRIS_XOL_20261222_adjustments',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=15000;
 IF @r<0 THROW 51000,'Could not acquire adjustment deployment lock.',1;
 IF COL_LENGTH('dbo.CONTRACT_XOL_TERMS','ActiveLayerId') IS NULL OR COL_LENGTH('dbo.XOL_INSTALLMENT','LastReminderAt') IS NULL
  THROW 51001,'Apply earlier XOL operational scripts first.',1;
 IF OBJECT_ID('dbo.XOL_LAYER_ADJUSTMENT','U') IS NULL
 CREATE TABLE dbo.XOL_LAYER_ADJUSTMENT(
  Id int IDENTITY(1,1) NOT NULL CONSTRAINT PK_XOL_LAYER_ADJUSTMENT PRIMARY KEY,
  LayerId int NOT NULL, ContractVersion bigint NOT NULL, LayerVersion bigint NOT NULL,
  Epi decimal(19,4) NULL, AchievedPremium decimal(19,4) NOT NULL, AdjustableRatePct decimal(19,8) NOT NULL,
  Mdp decimal(19,4) NOT NULL, Loading nvarchar(100) NULL, GrossAdjustedPremium decimal(19,4) NOT NULL, AdditionalPremium decimal(19,4) NOT NULL,
  CurrencyCode nvarchar(20) NOT NULL, CurrencyDecimalPlaces int NOT NULL, CreatedAt datetime2 NOT NULL, CreatedBy nvarchar(450) NOT NULL,
  CONSTRAINT FK_XOL_ADJUSTMENT_LAYER FOREIGN KEY(LayerId) REFERENCES dbo.CONTRACT_TREATY_NONPROP(Id_contract_nonprop),
  CONSTRAINT CK_XOL_ADJUSTMENT_AMOUNTS CHECK((Epi IS NULL OR Epi>=0) AND AchievedPremium>=0 AND Mdp>=0 AND GrossAdjustedPremium>=0 AND AdditionalPremium>=0),
  CONSTRAINT CK_XOL_ADJUSTMENT_RATE CHECK(AdjustableRatePct BETWEEN 0 AND 100),
  CONSTRAINT CK_XOL_ADJUSTMENT_PRECISION CHECK(CurrencyDecimalPlaces BETWEEN 0 AND 4)
 );
 IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.XOL_LAYER_ADJUSTMENT') AND name='UX_XOL_ADJUSTMENT_LAYER_VERSION')
 CREATE UNIQUE INDEX UX_XOL_ADJUSTMENT_LAYER_VERSION ON dbo.XOL_LAYER_ADJUSTMENT(LayerId,ContractVersion);
 COMMIT TRANSACTION;
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
 THROW;
END CATCH;
-- Verification: this query must succeed after deployment.
SELECT TOP(0) Id,LayerId,ContractVersion,LayerVersion,Epi,AchievedPremium,AdjustableRatePct,Mdp,Loading,GrossAdjustedPremium,AdditionalPremium,CurrencyCode,CurrencyDecimalPlaces,CreatedAt,CreatedBy FROM dbo.XOL_LAYER_ADJUSTMENT;
-- Rollback application with the additive table and audit history retained. Never drop financial history to downgrade.
