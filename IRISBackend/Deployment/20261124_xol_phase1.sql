-- XOL phase 1 foundation. Review the target and verify a recoverable backup before execution.
-- Apply BEFORE deploying the matching API. Does not run the imported EF migration chain.
SET NOCOUNT ON;
SET XACT_ABORT ON;
SELECT @@SERVERNAME ServerName, DB_NAME() DatabaseName;
IF DB_NAME()<>N'IRISBackend' AND DB_NAME() NOT LIKE N'IRISBackend[_]OutgoingTests[_]%'
 THROW 51124,'Unexpected database. Select the confirmed IRISBackend target.',1;
IF OBJECT_ID('dbo.CONTRACT','U') IS NULL OR OBJECT_ID('dbo.CONTRACT_TREATY_NONPROP','U') IS NULL
 THROW 51124,'Existing CONTRACT and CONTRACT_TREATY_NONPROP tables are required.',1;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @lock int;
 EXEC @lock=sys.sp_getapplock @Resource=N'IRIS:Schema:XOLPhase1',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=30000;
 IF @lock<0 THROW 51124,'Another XOL schema deployment is running.',1;
 IF COL_LENGTH('dbo.CONTRACT_TREATY_NONPROP','Retention') IS NULL ALTER TABLE dbo.CONTRACT_TREATY_NONPROP ADD [Retention] decimal(19,4) NULL;
 IF COL_LENGTH('dbo.CONTRACT_TREATY_NONPROP','AnnualTreatyCapacity') IS NULL ALTER TABLE dbo.CONTRACT_TREATY_NONPROP ADD [AnnualTreatyCapacity] decimal(19,4) NULL;
 IF COL_LENGTH('dbo.CONTRACT_TREATY_NONPROP','Loading') IS NULL ALTER TABLE dbo.CONTRACT_TREATY_NONPROP ADD [Loading] nvarchar(100) NULL;
 IF COL_LENGTH('dbo.CONTRACT_TREATY_NONPROP','CashLoss') IS NULL ALTER TABLE dbo.CONTRACT_TREATY_NONPROP ADD [CashLoss] decimal(19,4) NULL;
 IF COL_LENGTH('dbo.CONTRACT_TREATY_NONPROP','IsActive') IS NULL ALTER TABLE dbo.CONTRACT_TREATY_NONPROP ADD [IsActive] bit NOT NULL CONSTRAINT DF_XOL_layer_active DEFAULT(1);
 IF COL_LENGTH('dbo.CONTRACT_TREATY_NONPROP','Version') IS NULL ALTER TABLE dbo.CONTRACT_TREATY_NONPROP ADD [Version] bigint NOT NULL CONSTRAINT DF_XOL_layer_version DEFAULT(0);
 IF COL_LENGTH('dbo.CONTRACT_TREATY_NONPROP','CreatedAt') IS NULL ALTER TABLE dbo.CONTRACT_TREATY_NONPROP ADD [CreatedAt] datetime2 NULL;
 IF COL_LENGTH('dbo.CONTRACT_TREATY_NONPROP','CreatedBy') IS NULL ALTER TABLE dbo.CONTRACT_TREATY_NONPROP ADD [CreatedBy] nvarchar(450) NULL;
 IF COL_LENGTH('dbo.CONTRACT_TREATY_NONPROP','UpdatedAt') IS NULL ALTER TABLE dbo.CONTRACT_TREATY_NONPROP ADD [UpdatedAt] datetime2 NULL;
 IF COL_LENGTH('dbo.CONTRACT_TREATY_NONPROP','UpdatedBy') IS NULL ALTER TABLE dbo.CONTRACT_TREATY_NONPROP ADD [UpdatedBy] nvarchar(450) NULL;
 IF EXISTS(SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID('dbo.CONTRACT_TREATY_NONPROP') AND name='Adjustable_premium_rate_pct' AND TYPE_NAME(system_type_id)='int')
 ALTER TABLE dbo.CONTRACT_TREATY_NONPROP ALTER COLUMN Adjustable_premium_rate_pct decimal(19,8) NULL;
 IF OBJECT_ID('dbo.CONTRACT_XOL_TERMS','U') IS NULL
 CREATE TABLE dbo.CONTRACT_XOL_TERMS(
 IdContract int NOT NULL CONSTRAINT PK_CONTRACT_XOL_TERMS PRIMARY KEY,
 XolType nvarchar(50) NULL,LossBasis nvarchar(50) NULL,TreatyYear int NULL,TerritoriesExcluded nvarchar(max) NULL,
 EventDefinition nvarchar(max) NULL,EventWindow nvarchar(255) NULL,Hours int NULL,ParticipationShareBasis nvarchar(50) NULL,
 Version bigint NOT NULL,CreatedAt datetime2 NOT NULL,CreatedBy nvarchar(450) NOT NULL,UpdatedAt datetime2 NULL,UpdatedBy nvarchar(450) NULL,
 CONSTRAINT FK_CONTRACT_XOL_TERMS_CONTRACT FOREIGN KEY(IdContract) REFERENCES dbo.CONTRACT(Id_contract),
 CONSTRAINT CK_XOL_share_basis CHECK(ParticipationShareBasis IS NULL OR ParticipationShareBasis IN('Written','Signed')));
 IF OBJECT_ID('dbo.XOL_INSTALLMENT','U') IS NULL
 CREATE TABLE dbo.XOL_INSTALLMENT(
 Id int IDENTITY(1,1) NOT NULL CONSTRAINT PK_XOL_INSTALLMENT PRIMARY KEY,
 LayerId int NOT NULL,Sequence int NOT NULL,ExpectedSettlementDate date NULL,Amount decimal(19,4) NULL,SettlementDate date NULL,
 CreatedAt datetime2 NOT NULL,CreatedBy nvarchar(450) NOT NULL,UpdatedAt datetime2 NULL,UpdatedBy nvarchar(450) NULL,
 CONSTRAINT FK_XOL_INSTALLMENT_LAYER FOREIGN KEY(LayerId) REFERENCES dbo.CONTRACT_TREATY_NONPROP(Id_contract_nonprop) ON DELETE CASCADE,
 CONSTRAINT CK_XOL_INSTALLMENT_sequence CHECK(Sequence>0),CONSTRAINT CK_XOL_INSTALLMENT_amount CHECK(Amount IS NULL OR Amount>=0));
 IF OBJECT_ID('dbo.XOL_REINSTATEMENT','U') IS NULL
 CREATE TABLE dbo.XOL_REINSTATEMENT(
 Id int IDENTITY(1,1) NOT NULL CONSTRAINT PK_XOL_REINSTATEMENT PRIMARY KEY,
 LayerId int NOT NULL,Sequence int NOT NULL,Condition nvarchar(50) NOT NULL,
 CreatedAt datetime2 NOT NULL,CreatedBy nvarchar(450) NOT NULL,UpdatedAt datetime2 NULL,UpdatedBy nvarchar(450) NULL,
 CONSTRAINT FK_XOL_REINSTATEMENT_LAYER FOREIGN KEY(LayerId) REFERENCES dbo.CONTRACT_TREATY_NONPROP(Id_contract_nonprop) ON DELETE CASCADE,
 CONSTRAINT CK_XOL_REINSTATEMENT_sequence CHECK(Sequence>0),
 CONSTRAINT CK_XOL_REINSTATEMENT_condition CHECK(Condition IN('ProRataCapacityAndPeriod','ProRataCapacity','Free')));
 IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.XOL_INSTALLMENT') AND name='IX_XolInstallment_LayerId_Sequence')
 CREATE UNIQUE INDEX IX_XolInstallment_LayerId_Sequence ON dbo.XOL_INSTALLMENT(LayerId,Sequence);
 IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.XOL_REINSTATEMENT') AND name='IX_XolReinstatement_LayerId_Sequence')
 CREATE UNIQUE INDEX IX_XolReinstatement_LayerId_Sequence ON dbo.XOL_REINSTATEMENT(LayerId,Sequence);
 COMMIT TRANSACTION;
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
 THROW;
END CATCH;
SELECT OBJECT_NAME(object_id) TableName,name ColumnName,TYPE_NAME(system_type_id) DataType,precision,scale
FROM sys.columns WHERE object_id IN(OBJECT_ID('dbo.CONTRACT_XOL_TERMS'),OBJECT_ID('dbo.XOL_INSTALLMENT'),OBJECT_ID('dbo.XOL_REINSTATEMENT'))
 OR (object_id=OBJECT_ID('dbo.CONTRACT_TREATY_NONPROP') AND name IN('Retention','Version','CashLoss','Adjustable_premium_rate_pct'));
-- Recovery: retain the additive schema when rolling images back. Restore the verified backup only under a reviewed outage plan.
