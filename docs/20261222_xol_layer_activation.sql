-- SCRUM-140. Apply after Deployment/20261124_xol_phase1.sql, before new application.
-- Additive only: NULL ActiveLayerId resolves to first active layer. No settlement/backfill changes.
SET XACT_ABORT ON;
BEGIN TRY
 BEGIN TRAN;
 DECLARE @lock int; EXEC @lock=sys.sp_getapplock @Resource=N'IRIS_XOL_20261222_activation',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=15000;
 IF @lock<0 THROW 51000,'Could not acquire XOL deployment lock.',1;
 IF OBJECT_ID('dbo.CONTRACT_XOL_TERMS','U') IS NULL OR OBJECT_ID('dbo.XOL_INSTALLMENT','U') IS NULL THROW 51001,'Apply XOL phase 1 first.',1;
 IF COL_LENGTH('dbo.CONTRACT_XOL_TERMS','ActiveLayerId') IS NULL ALTER TABLE dbo.CONTRACT_XOL_TERMS ADD ActiveLayerId int NULL;
 IF NOT EXISTS(SELECT 1 FROM sys.foreign_key_columns WHERE parent_object_id=OBJECT_ID('dbo.CONTRACT_XOL_TERMS') AND COL_NAME(parent_object_id,parent_column_id)='ActiveLayerId')
 EXEC(N'ALTER TABLE dbo.CONTRACT_XOL_TERMS WITH CHECK ADD CONSTRAINT FK_XOL_ACTIVE_LAYER FOREIGN KEY(ActiveLayerId) REFERENCES dbo.CONTRACT_TREATY_NONPROP(Id_contract_nonprop)');
 IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.CONTRACT_XOL_TERMS') AND name='IX_XOL_ACTIVE_LAYER')
 EXEC(N'CREATE INDEX IX_XOL_ACTIVE_LAYER ON dbo.CONTRACT_XOL_TERMS(ActiveLayerId)');
 IF OBJECT_ID('dbo.XOL_LAYER_ACTIVATION','U') IS NULL
 CREATE TABLE dbo.XOL_LAYER_ACTIVATION(
 Id int IDENTITY(1,1) NOT NULL CONSTRAINT PK_XOL_LAYER_ACTIVATION PRIMARY KEY,
 IdContract int NOT NULL,LayerId int NOT NULL,PreviousLayerId int NULL,ActivatedAt datetime2 NOT NULL,ActivatedBy nvarchar(450) NOT NULL,
 CONSTRAINT FK_XOL_ACTIVATION_CONTRACT FOREIGN KEY(IdContract) REFERENCES dbo.CONTRACT_XOL_TERMS(IdContract),
 CONSTRAINT FK_XOL_ACTIVATION_LAYER FOREIGN KEY(LayerId) REFERENCES dbo.CONTRACT_TREATY_NONPROP(Id_contract_nonprop),
 CONSTRAINT FK_XOL_ACTIVATION_PREVIOUS FOREIGN KEY(PreviousLayerId) REFERENCES dbo.CONTRACT_TREATY_NONPROP(Id_contract_nonprop));
 IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.XOL_LAYER_ACTIVATION') AND name='UX_XOL_ACTIVATION_CONTRACT_LAYER')
 CREATE UNIQUE INDEX UX_XOL_ACTIVATION_CONTRACT_LAYER ON dbo.XOL_LAYER_ACTIVATION(IdContract,LayerId);
 IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.XOL_LAYER_ACTIVATION') AND name='IX_XOL_ACTIVATION_PREVIOUS')
 CREATE INDEX IX_XOL_ACTIVATION_PREVIOUS ON dbo.XOL_LAYER_ACTIVATION(PreviousLayerId);
 IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.XOL_LAYER_ACTIVATION') AND name='IX_XOL_ACTIVATION_LAYER')
 CREATE INDEX IX_XOL_ACTIVATION_LAYER ON dbo.XOL_LAYER_ACTIVATION(LayerId);
 COMMIT;
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK;
 THROW;
END CATCH;
-- Verify: columns, trusted FKs, activation history; old unpaid installments must remain unchanged.
-- Rollback: retain additive schema and history when rolling application back. Never drop history to downgrade.
