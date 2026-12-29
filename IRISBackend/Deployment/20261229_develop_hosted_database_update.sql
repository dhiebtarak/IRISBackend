/* IRIS develop hosted upgrade - 29 December 2026.
   Backend 8d87e84717371a16e24e62f9868959a6deffde76; frontend f15581d2064d76bd19bdd9698bf757762068a027.
   Self-contained SQL Server 2017+ / compatibility level 130+. No EF history changes.
   DEFAULT IS READ-ONLY PREFLIGHT. Return its results for review before approving hosted execution.
   After target-specific approval, change @ApplyUpgrade to 1 in the operator's reviewed copy.
   Currency policy is separately explicit below; existing currency IDs are NEVER merged.
   Stop application writes/workers; prevent concurrent deployments; verify and export a backup first.
   Execute with sqlcmd -I -b -f 65001 -y 0 -w 65535 -d IRISBackend -i <this-file>.
   All persistent DDL/data changes are in ONE transaction. Temp manifests and session settings are not.
   No startup migrations, external includes, filesystem access, sequence reset or business-table deletion.
*/
USE [IRISBackend];
GO
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;
SET ANSI_NULL_DFLT_ON ON;
SET XACT_ABORT ON;

DECLARE @ApplyUpgrade bit = 0; -- 0 = read-only preflight; 1 = approved atomic upgrade.
DECLARE @XofAction nvarchar(30) = N'REVIEW';
-- REVIEW: stop an upgrade if XOF is absent; no currency writes are inferred.
-- ADD_XOF_KEEP_LEGACY: explicitly approve a new, non-default XOF row (0 decimals), keep all old IDs/rows.
-- RENAME_REVIEWED_LEGACY: explicitly approve code/symbol rename on ONE reviewed FCFA/FFCA ID below.
-- Historical financial FKs and issued document/snapshot text are never rewritten by either policy.
DECLARE @ReviewedLegacyCurrencyId int = NULL; -- Required only for RENAME_REVIEWED_LEGACY.

IF DB_NAME() <> N'IRISBackend' THROW 53000,N'Wrong database; IRISBackend is required.',1;
IF @@TRANCOUNT <> 0 THROW 53001,N'Run outside any existing transaction.',1;
IF CONVERT(int,SERVERPROPERTY('ProductMajorVersion'))<14 OR
   (SELECT compatibility_level FROM sys.databases WHERE name=DB_NAME())<130
 THROW 53002,N'SQL Server 2017+ and compatibility level 130+ required; change neither automatically.',1;
IF N'a' COLLATE DATABASE_DEFAULT <> N'A' COLLATE DATABASE_DEFAULT
 THROW 53003,N'This reviewed export uses case-insensitive identifiers; review a case-sensitive target separately.',1;
IF @XofAction NOT IN (N'REVIEW',N'ADD_XOF_KEEP_LEGACY',N'RENAME_REVIEWED_LEGACY')
 THROW 53004,N'Unrecognized explicit XOF policy.',1;
IF @XofAction=N'RENAME_REVIEWED_LEGACY' AND @ReviewedLegacyCurrencyId IS NULL
 THROW 53009,N'Explicit legacy currency ID required for the approved rename policy.',1;

-- Only session-local temporary work tables are removed on repeat execution in the same connection.
DROP TABLE IF EXISTS #Tables,#Columns,#Keys,#Indexes,#Fks,#Checks,#Plan,#Actions,#BeforeRows,#BeforeMoney,#DataReview;
-- Reviewed structural manifest: exported schema + known Claims deployments + additive source SQL.
-- Core tables must already exist. The 15 application-extension tables may be created.
CREATE TABLE #Tables(TableName sysname COLLATE DATABASE_DEFAULT PRIMARY KEY,AllowCreate bit,CreateSql nvarchar(max),Ordinal int);
CREATE TABLE #Columns(TableName sysname COLLATE DATABASE_DEFAULT,ColumnName sysname COLLATE DATABASE_DEFAULT,TypeName sysname COLLATE DATABASE_DEFAULT,TypeSql nvarchar(100),MaxLength int,Precision int,Scale int,Nullable bit,IdentityFlag bit,DefaultSql nvarchar(max),Policy nvarchar(30),Allowed nvarchar(30),PRIMARY KEY(TableName,ColumnName));
CREATE TABLE #Keys(TableName sysname COLLATE DATABASE_DEFAULT,Name sysname COLLATE DATABASE_DEFAULT,Keys nvarchar(max),GroupKeys nvarchar(max));
CREATE TABLE #Indexes(TableName sysname COLLATE DATABASE_DEFAULT,Name sysname COLLATE DATABASE_DEFAULT,Keys nvarchar(max),GroupKeys nvarchar(max),IsUnique bit,Filter nvarchar(max),Includes nvarchar(max));
CREATE TABLE #Fks(TableName sysname COLLATE DATABASE_DEFAULT,Name sysname COLLATE DATABASE_DEFAULT,Keys nvarchar(max),Target sysname COLLATE DATABASE_DEFAULT,TargetKeys nvarchar(max),DeleteAction nvarchar(30),UpdateAction nvarchar(30),Predicate nvarchar(max),NotNull nvarchar(max),ParentFirst sysname COLLATE DATABASE_DEFAULT);
CREATE TABLE #Checks(TableName sysname COLLATE DATABASE_DEFAULT,Name sysname COLLATE DATABASE_DEFAULT,Definition nvarchar(max));
INSERT #Tables
SELECT * FROM OPENJSON(N'[
{"TableName":"AUTH_SESSION","AllowCreate":true,"CreateSql":"CREATE TABLE dbo.[AUTH_SESSION] (\n    [Id] uniqueidentifier NOT NULL,\n    [UserId] nvarchar(450) NOT NULL,\n    [SessionIdentifier] nvarchar(64) NOT NULL,\n    [LoginAtUtc] datetime2(7) NOT NULL,\n    [LastActivityAtUtc] datetime2(7) NOT NULL,\n    [LogoutAtUtc] datetime2(7) NULL,\n    [ExpiresAtUtc] datetime2(7) NOT NULL,\n    [RevokedAtUtc] datetime2(7) NULL,\n    [RevokedByUserId] nvarchar(450) NULL,\n    [RevocationReason] nvarchar(200) NULL,\n    [Status] nvarchar(20) NOT NULL,\n    [IpAddress] nvarchar(64) NULL,\n    [UserAgent] nvarchar(512) NULL,\n    [Browser] nvarchar(50) NULL,\n    [OperatingSystem] nvarchar(50) NULL,\n    [DeviceType] nvarchar(30) NULL,\n    [CreatedAtUtc] datetime2(7) NOT NULL,\n    [UpdatedAtUtc] datetime2(7) NOT NULL\n);","Ordinal":0},
{"TableName":"AVOIR_REFUND_SETTLEMENT","AllowCreate":false,"CreateSql":null,"Ordinal":1},
{"TableName":"AspNetRoleClaims","AllowCreate":false,"CreateSql":null,"Ordinal":2},
{"TableName":"AspNetRoles","AllowCreate":false,"CreateSql":null,"Ordinal":3},
{"TableName":"AspNetUserClaims","AllowCreate":false,"CreateSql":null,"Ordinal":4},
{"TableName":"AspNetUserLogins","AllowCreate":false,"CreateSql":null,"Ordinal":5},
{"TableName":"AspNetUserRoles","AllowCreate":false,"CreateSql":null,"Ordinal":6},
{"TableName":"AspNetUserTokens","AllowCreate":false,"CreateSql":null,"Ordinal":7},
{"TableName":"AspNetUsers","AllowCreate":false,"CreateSql":null,"Ordinal":8},
{"TableName":"BANK_RECEIPT","AllowCreate":false,"CreateSql":null,"Ordinal":9},
{"TableName":"CLAIM","AllowCreate":false,"CreateSql":null,"Ordinal":10},
{"TableName":"COLLECTION_NOTE","AllowCreate":false,"CreateSql":null,"Ordinal":11},
{"TableName":"CONTRACT","AllowCreate":false,"CreateSql":null,"Ordinal":12},
{"TableName":"CONTRACT_COVERAGE_SELECTION","AllowCreate":false,"CreateSql":null,"Ordinal":13},
{"TableName":"CONTRACT_FAC","AllowCreate":false,"CreateSql":null,"Ordinal":14},
{"TableName":"CONTRACT_PANEL","AllowCreate":false,"CreateSql":null,"Ordinal":15},
{"TableName":"CONTRACT_TREATY_NONPROP","AllowCreate":false,"CreateSql":null,"Ordinal":16},
{"TableName":"CONTRACT_TREATY_PROP","AllowCreate":false,"CreateSql":null,"Ordinal":17},
{"TableName":"CONTRACT_TREATY_PROP_QUOTA_SHARE","AllowCreate":false,"CreateSql":null,"Ordinal":18},
{"TableName":"CONTRACT_TREATY_PROP_SURPLUS","AllowCreate":false,"CreateSql":null,"Ordinal":19},
{"TableName":"CONTRACT_UMR_SEQUENCE","AllowCreate":false,"CreateSql":null,"Ordinal":20},
{"TableName":"CONTRACT_XOL_TERMS","AllowCreate":true,"CreateSql":"CREATE TABLE dbo.[CONTRACT_XOL_TERMS] (\n    [IdContract] int NOT NULL,\n    [XolType] nvarchar(50) NULL,\n    [LossBasis] nvarchar(50) NULL,\n    [TreatyYear] int NULL,\n    [TerritoriesExcluded] nvarchar(max) NULL,\n    [EventDefinition] nvarchar(max) NULL,\n    [EventWindow] nvarchar(255) NULL,\n    [Hours] int NULL,\n    [ParticipationShareBasis] nvarchar(50) NULL,\n    [Version] bigint NOT NULL,\n    [CreatedAt] datetime2(7) NOT NULL,\n    [CreatedBy] nvarchar(450) NOT NULL,\n    [UpdatedAt] datetime2(7) NULL,\n    [UpdatedBy] nvarchar(450) NULL,\n    [ActiveLayerId] int NULL\n);","Ordinal":21},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","AllowCreate":false,"CreateSql":null,"Ordinal":22},
{"TableName":"COUNTERPARTY_CONTACT","AllowCreate":true,"CreateSql":"CREATE TABLE dbo.[COUNTERPARTY_CONTACT] (\n    [Id] int IDENTITY(1,1) NOT NULL,\n    [CounterpartyId] int NOT NULL,\n    [SortOrder] int NOT NULL,\n    [Email] nvarchar(256) NULL,\n    [PhoneNumber] nvarchar(32) NULL\n);","Ordinal":23},
{"TableName":"COUNTERPARTY_TYPE_ASSIGNMENT","AllowCreate":false,"CreateSql":null,"Ordinal":24},
{"TableName":"COVERAGE_ITEM","AllowCreate":false,"CreateSql":null,"Ordinal":25},
{"TableName":"COVERAGE_RELATION","AllowCreate":false,"CreateSql":null,"Ordinal":26},
{"TableName":"CURRENCY","AllowCreate":false,"CreateSql":null,"Ordinal":27},
{"TableName":"Counterparties","AllowCreate":false,"CreateSql":null,"Ordinal":28},
{"TableName":"DISBURSEMENT","AllowCreate":false,"CreateSql":null,"Ordinal":29},
{"TableName":"DOCUMENT_ATTACHMENT","AllowCreate":false,"CreateSql":null,"Ordinal":30},
{"TableName":"ENDORSEMENT","AllowCreate":false,"CreateSql":null,"Ordinal":31},
{"TableName":"INVOICE","AllowCreate":false,"CreateSql":null,"Ordinal":32},
{"TableName":"INVOICE_CREDIT_APPLICATION","AllowCreate":false,"CreateSql":null,"Ordinal":33},
{"TableName":"INVOICE_NUMBER_SEQUENCE","AllowCreate":false,"CreateSql":null,"Ordinal":34},
{"TableName":"INVOICE_PAIRING_OPERATION","AllowCreate":false,"CreateSql":null,"Ordinal":35},
{"TableName":"INVOICE_PAIRING_OPERATION_LINE","AllowCreate":false,"CreateSql":null,"Ordinal":36},
{"TableName":"INVOICE_PANEL_ALLOCATION","AllowCreate":false,"CreateSql":null,"Ordinal":37},
{"TableName":"IRIS_BANK_ACCOUNT","AllowCreate":false,"CreateSql":null,"Ordinal":38},
{"TableName":"NOTIFICATION","AllowCreate":false,"CreateSql":null,"Ordinal":39},
{"TableName":"OUTGOING_CLOSING","AllowCreate":false,"CreateSql":null,"Ordinal":40},
{"TableName":"OUTGOING_CLOSING_LINE","AllowCreate":false,"CreateSql":null,"Ordinal":41},
{"TableName":"PREMIUM_REF","AllowCreate":false,"CreateSql":null,"Ordinal":42},
{"TableName":"PROP_DEFICIT","AllowCreate":true,"CreateSql":"CREATE TABLE dbo.[PROP_DEFICIT] (\n    [Id] int IDENTITY(1,1) NOT NULL,\n    [PropId] int NOT NULL,\n    [OriginStatementId] int NOT NULL,\n    [OriginPeriodStart] date NOT NULL,\n    [OriginPeriodEnd] date NOT NULL,\n    [ExpiresOn] date NULL,\n    [OriginalAmount] decimal(19,4) NOT NULL,\n    [RemainingAmount] decimal(19,4) NOT NULL,\n    [ConsumedAmount] decimal(19,4) NOT NULL,\n    [IsAt100Percent] bit NOT NULL,\n    [Status] nvarchar(max) NOT NULL,\n    [CreatedAt] datetime2(7) NOT NULL,\n    [CreatedBy] nvarchar(450) NOT NULL,\n    [UpdatedAt] datetime2(7) NULL,\n    [UpdatedBy] nvarchar(450) NULL\n);","Ordinal":43},
{"TableName":"PROP_DEFICIT_USE","AllowCreate":true,"CreateSql":"CREATE TABLE dbo.[PROP_DEFICIT_USE] (\n    [Id] int IDENTITY(1,1) NOT NULL,\n    [DeficitId] int NOT NULL,\n    [StatementId] int NOT NULL,\n    [Amount] decimal(19,4) NOT NULL,\n    [CreatedAt] datetime2(7) NOT NULL,\n    [CreatedBy] nvarchar(450) NOT NULL\n);","Ordinal":44},
{"TableName":"PROP_FREQUENCY","AllowCreate":true,"CreateSql":"CREATE TABLE dbo.[PROP_FREQUENCY] (\n    [PropId] int NOT NULL,\n    [Frequency] nvarchar(max) NOT NULL,\n    [StatementDelayUnit] nvarchar(max) NOT NULL,\n    [StatementDelay] int NOT NULL,\n    [SettlementDelayUnit] nvarchar(max) NOT NULL,\n    [SettlementDelay] int NOT NULL,\n    [CreatedAt] datetime2(7) NOT NULL,\n    [CreatedBy] nvarchar(450) NOT NULL,\n    [UpdatedAt] datetime2(7) NULL,\n    [UpdatedBy] nvarchar(450) NULL\n);","Ordinal":45},
{"TableName":"PROP_RESERVE_CONFIG","AllowCreate":true,"CreateSql":"CREATE TABLE dbo.[PROP_RESERVE_CONFIG] (\n    [PropId] int NOT NULL,\n    [Kind] nvarchar(10) NOT NULL,\n    [RatePct] decimal(19,8) NULL,\n    [ReleaseTiming] nvarchar(max) NOT NULL,\n    [InterestPct] decimal(19,8) NULL,\n    [TaxPct] decimal(19,8) NULL,\n    [CreatedAt] datetime2(7) NOT NULL,\n    [CreatedBy] nvarchar(450) NOT NULL,\n    [UpdatedAt] datetime2(7) NULL,\n    [UpdatedBy] nvarchar(450) NULL\n);","Ordinal":46},
{"TableName":"PROP_RESERVE_RELEASE","AllowCreate":true,"CreateSql":"CREATE TABLE dbo.[PROP_RESERVE_RELEASE] (\n    [Id] int IDENTITY(1,1) NOT NULL,\n    [StatementId] int NOT NULL,\n    [RetentionId] int NOT NULL,\n    [Amount] decimal(19,4) NOT NULL,\n    [InterestAmount] decimal(19,4) NOT NULL,\n    [TaxAmount] decimal(19,4) NOT NULL,\n    [ValueSource] nvarchar(max) NOT NULL,\n    [CreatedAt] datetime2(7) NOT NULL,\n    [CreatedBy] nvarchar(450) NOT NULL\n);","Ordinal":47},
{"TableName":"PROP_RETAINED_RESERVE","AllowCreate":true,"CreateSql":"CREATE TABLE dbo.[PROP_RETAINED_RESERVE] (\n    [Id] int IDENTITY(1,1) NOT NULL,\n    [StatementId] int NOT NULL,\n    [Kind] nvarchar(10) NOT NULL,\n    [BaseAmount] decimal(19,4) NULL,\n    [CalculatedAmount] decimal(19,4) NULL,\n    [ValueSource] nvarchar(max) NOT NULL,\n    [RatePct] decimal(19,8) NOT NULL,\n    [OriginalAmount] decimal(19,4) NOT NULL,\n    [ReleasedAmount] decimal(19,4) NOT NULL,\n    [IsAt100Percent] bit NOT NULL,\n    [ReleaseTiming] nvarchar(max) NOT NULL,\n    [DueStatementNumber] int NULL,\n    [DuePeriodStart] date NULL,\n    [RetainedOn] date NULL,\n    [InterestPct] decimal(19,8) NULL,\n    [TaxPct] decimal(19,8) NULL,\n    [Status] nvarchar(max) NOT NULL,\n    [CreatedAt] datetime2(7) NOT NULL,\n    [CreatedBy] nvarchar(450) NOT NULL,\n    [UpdatedAt] datetime2(7) NULL,\n    [UpdatedBy] nvarchar(450) NULL\n);","Ordinal":48},
{"TableName":"PROP_STATEMENT","AllowCreate":true,"CreateSql":"CREATE TABLE dbo.[PROP_STATEMENT] (\n    [Id] int IDENTITY(1,1) NOT NULL,\n    [PropId] int NOT NULL,\n    [Number] int NOT NULL,\n    [PeriodStart] date NOT NULL,\n    [PeriodEnd] date NOT NULL,\n    [ExpectedStatementDate] date NOT NULL,\n    [ExpectedSettlementDate] date NOT NULL,\n    [ReceivingDate] date NULL,\n    [DraftReceivingDate] date NULL,\n    [SettledDate] date NULL,\n    [Status] nvarchar(max) NOT NULL,\n    [IsAt100Percent] bit NOT NULL,\n    [AppliedShareBasis] nvarchar(max) NOT NULL,\n    [AppliedSharePct] decimal(19,8) NULL,\n    [TotalCredit] decimal(19,4) NOT NULL,\n    [TotalDebit] decimal(19,4) NOT NULL,\n    [Balance] decimal(19,4) NOT NULL,\n    [ShareAmount] decimal(19,4) NULL,\n    [AmountAt100Percent] decimal(19,4) NULL,\n    [CalculationInputs] nvarchar(max) NULL,\n    [CalculationBreakdown] nvarchar(max) NULL,\n    [LastReminderAt] datetime2(7) NULL,\n    [ReminderIntervalDays] int NOT NULL,\n    [PremiumReference] nvarchar(max) NULL,\n    [ClosingIssueDate] date NULL,\n    [CreatedAt] datetime2(7) NOT NULL,\n    [CreatedBy] nvarchar(450) NOT NULL,\n    [UpdatedAt] datetime2(7) NULL,\n    [UpdatedBy] nvarchar(450) NULL\n);","Ordinal":49},
{"TableName":"PROP_STATEMENT_ENTRY","AllowCreate":true,"CreateSql":"CREATE TABLE dbo.[PROP_STATEMENT_ENTRY] (\n    [StatementId] int NOT NULL,\n    [Code] nvarchar(40) NOT NULL,\n    [Amount] decimal(19,4) NOT NULL,\n    [IsManualOverride] bit NOT NULL,\n    [ValueSource] nvarchar(max) NOT NULL,\n    [CreatedAt] datetime2(7) NOT NULL,\n    [CreatedBy] nvarchar(450) NOT NULL,\n    [UpdatedAt] datetime2(7) NULL,\n    [UpdatedBy] nvarchar(450) NULL\n);","Ordinal":50},
{"TableName":"RECEIPT_ALLOCATION","AllowCreate":false,"CreateSql":null,"Ordinal":51},
{"TableName":"REMITTANCE_REF","AllowCreate":false,"CreateSql":null,"Ordinal":52},
{"TableName":"SLIP_TEMPLATE","AllowCreate":false,"CreateSql":null,"Ordinal":53},
{"TableName":"UserLoginAudits","AllowCreate":false,"CreateSql":null,"Ordinal":54},
{"TableName":"XOL_INSTALLMENT","AllowCreate":true,"CreateSql":"CREATE TABLE dbo.[XOL_INSTALLMENT] (\n    [Id] int IDENTITY(1,1) NOT NULL,\n    [LayerId] int NOT NULL,\n    [Sequence] int NOT NULL,\n    [ExpectedSettlementDate] date NULL,\n    [Amount] decimal(19,4) NULL,\n    [SettlementDate] date NULL,\n    [CreatedAt] datetime2(7) NOT NULL,\n    [CreatedBy] nvarchar(450) NOT NULL,\n    [UpdatedAt] datetime2(7) NULL,\n    [UpdatedBy] nvarchar(450) NULL,\n    [LastReminderAt] datetime2(7) NULL,\n    [ReminderIntervalDays] int NOT NULL DEFAULT ((15))\n);","Ordinal":55},
{"TableName":"XOL_LAYER_ACTIVATION","AllowCreate":true,"CreateSql":"CREATE TABLE dbo.[XOL_LAYER_ACTIVATION] (\n    [Id] int IDENTITY(1,1) NOT NULL,\n    [IdContract] int NOT NULL,\n    [LayerId] int NOT NULL,\n    [PreviousLayerId] int NULL,\n    [ActivatedAt] datetime2(7) NOT NULL,\n    [ActivatedBy] nvarchar(450) NOT NULL\n);","Ordinal":56},
{"TableName":"XOL_LAYER_ADJUSTMENT","AllowCreate":true,"CreateSql":"CREATE TABLE dbo.[XOL_LAYER_ADJUSTMENT] (\n    [Id] int IDENTITY(1,1) NOT NULL,\n    [LayerId] int NOT NULL,\n    [ContractVersion] bigint NOT NULL,\n    [LayerVersion] bigint NOT NULL,\n    [Epi] decimal(19,4) NULL,\n    [AchievedPremium] decimal(19,4) NOT NULL,\n    [AdjustableRatePct] decimal(19,8) NOT NULL,\n    [Mdp] decimal(19,4) NOT NULL,\n    [Loading] nvarchar(100) NULL,\n    [GrossAdjustedPremium] decimal(19,4) NOT NULL,\n    [AdditionalPremium] decimal(19,4) NOT NULL,\n    [CurrencyCode] nvarchar(20) NOT NULL,\n    [CurrencyDecimalPlaces] int NOT NULL,\n    [CreatedAt] datetime2(7) NOT NULL,\n    [CreatedBy] nvarchar(450) NOT NULL\n);","Ordinal":57},
{"TableName":"XOL_REINSTATEMENT","AllowCreate":true,"CreateSql":"CREATE TABLE dbo.[XOL_REINSTATEMENT] (\n    [Id] int IDENTITY(1,1) NOT NULL,\n    [LayerId] int NOT NULL,\n    [Sequence] int NOT NULL,\n    [Condition] nvarchar(50) NOT NULL,\n    [CreatedAt] datetime2(7) NOT NULL,\n    [CreatedBy] nvarchar(450) NOT NULL,\n    [UpdatedAt] datetime2(7) NULL,\n    [UpdatedBy] nvarchar(450) NULL\n);","Ordinal":58}
]') WITH (TableName sysname,AllowCreate bit,CreateSql nvarchar(max),Ordinal int);
INSERT #Columns
SELECT * FROM OPENJSON(N'[
{"TableName":"AUTH_SESSION","ColumnName":"Id","TypeName":"uniqueidentifier","TypeSql":"uniqueidentifier","MaxLength":16,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AUTH_SESSION","ColumnName":"UserId","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AUTH_SESSION","ColumnName":"SessionIdentifier","TypeName":"nvarchar","TypeSql":"nvarchar(64)","MaxLength":128,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AUTH_SESSION","ColumnName":"LoginAtUtc","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AUTH_SESSION","ColumnName":"LastActivityAtUtc","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AUTH_SESSION","ColumnName":"LogoutAtUtc","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AUTH_SESSION","ColumnName":"ExpiresAtUtc","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AUTH_SESSION","ColumnName":"RevokedAtUtc","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AUTH_SESSION","ColumnName":"RevokedByUserId","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AUTH_SESSION","ColumnName":"RevocationReason","TypeName":"nvarchar","TypeSql":"nvarchar(200)","MaxLength":400,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AUTH_SESSION","ColumnName":"Status","TypeName":"nvarchar","TypeSql":"nvarchar(20)","MaxLength":40,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AUTH_SESSION","ColumnName":"IpAddress","TypeName":"nvarchar","TypeSql":"nvarchar(64)","MaxLength":128,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AUTH_SESSION","ColumnName":"UserAgent","TypeName":"nvarchar","TypeSql":"nvarchar(512)","MaxLength":1024,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AUTH_SESSION","ColumnName":"Browser","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AUTH_SESSION","ColumnName":"OperatingSystem","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AUTH_SESSION","ColumnName":"DeviceType","TypeName":"nvarchar","TypeSql":"nvarchar(30)","MaxLength":60,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AUTH_SESSION","ColumnName":"CreatedAtUtc","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AUTH_SESSION","ColumnName":"UpdatedAtUtc","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AVOIR_REFUND_SETTLEMENT","ColumnName":"id_avoir_refund_settlement","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AVOIR_REFUND_SETTLEMENT","ColumnName":"avoir_invoice_id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AVOIR_REFUND_SETTLEMENT","ColumnName":"id_bank_receipt","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AVOIR_REFUND_SETTLEMENT","ColumnName":"id_remittance_ref","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AVOIR_REFUND_SETTLEMENT","ColumnName":"amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AVOIR_REFUND_SETTLEMENT","ColumnName":"idempotency_key","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AVOIR_REFUND_SETTLEMENT","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AVOIR_REFUND_SETTLEMENT","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AVOIR_REFUND_SETTLEMENT","ColumnName":"is_active","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((1))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetRoleClaims","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetRoleClaims","ColumnName":"RoleId","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetRoleClaims","ColumnName":"ClaimType","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetRoleClaims","ColumnName":"ClaimValue","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetRoles","ColumnName":"Id","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetRoles","ColumnName":"Name","TypeName":"nvarchar","TypeSql":"nvarchar(256)","MaxLength":512,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetRoles","ColumnName":"NormalizedName","TypeName":"nvarchar","TypeSql":"nvarchar(256)","MaxLength":512,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetRoles","ColumnName":"ConcurrencyStamp","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUserClaims","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUserClaims","ColumnName":"UserId","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUserClaims","ColumnName":"ClaimType","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUserClaims","ColumnName":"ClaimValue","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUserLogins","ColumnName":"LoginProvider","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUserLogins","ColumnName":"ProviderKey","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUserLogins","ColumnName":"ProviderDisplayName","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUserLogins","ColumnName":"UserId","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUserRoles","ColumnName":"UserId","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUserRoles","ColumnName":"RoleId","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUserTokens","ColumnName":"UserId","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUserTokens","ColumnName":"LoginProvider","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUserTokens","ColumnName":"Name","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUserTokens","ColumnName":"Value","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"Id","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"UserName","TypeName":"nvarchar","TypeSql":"nvarchar(256)","MaxLength":512,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"NormalizedUserName","TypeName":"nvarchar","TypeSql":"nvarchar(256)","MaxLength":512,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"Email","TypeName":"nvarchar","TypeSql":"nvarchar(256)","MaxLength":512,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"NormalizedEmail","TypeName":"nvarchar","TypeSql":"nvarchar(256)","MaxLength":512,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"EmailConfirmed","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"PasswordHash","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"SecurityStamp","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"ConcurrencyStamp","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"PhoneNumber","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"PhoneNumberConfirmed","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"TwoFactorEnabled","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"LockoutEnd","TypeName":"datetimeoffset","TypeSql":"datetimeoffset(7)","MaxLength":10,"Precision":34,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"LockoutEnabled","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"AccessFailedCount","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"FullName","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"(N'''')","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"Department","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"(N'''')","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"AspNetUsers","ColumnName":"Position","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"(N'''')","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"id_bank_receipt","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"id_bank_account","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"reception_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"operation_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"amount_received","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"id_currency","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"applied_exchange_rate","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"amount_received_tnd","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"exchange_difference","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"settlement_method","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"collection_type","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"bank_reference","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"settlement_label","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"details_status","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"reason","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"updated_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"updated_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"id_counterparty","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"Business_reference","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"Declared_invoice_month","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"BANK_RECEIPT","ColumnName":"Declared_invoice_number","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"claim_ref","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"id_contract","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"id_user","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"legacy_claim_id","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"claim_number","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"underwriting_year","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"date_of_loss","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"notification_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"closing_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"status","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"payment_status","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"gross_loss_amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"deductible","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"expert_fees","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"id_currency","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"applied_exchange_rate","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"expert_name","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"amount_recovered","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"amount_outstanding","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"last_reminder_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"description","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"amount_in_words","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"updated_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"updated_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"estimated_loss","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"paid_loss","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"Other_fees","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"Signed_share_snapshot","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"Collection_amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"Processing_mode","TypeName":"nvarchar","TypeSql":"nvarchar(40)","MaxLength":80,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"Collection_reference","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"Collection_issued_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"Collection_issued_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"Contract_name_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"Umr_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"Currency_code_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(20)","MaxLength":40,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"Collection_pdf","TypeName":"varbinary","TypeSql":"varbinary(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"Invoicing_version","TypeName":"bigint","TypeSql":"bigint","MaxLength":8,"Precision":19,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"Invoiced_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"Invoiced_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CLAIM","ColumnName":"Invoicing_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COLLECTION_NOTE","ColumnName":"id_collection_note","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COLLECTION_NOTE","ColumnName":"id_claim","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COLLECTION_NOTE","ColumnName":"id_counterparty","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COLLECTION_NOTE","ColumnName":"amount_claimed","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COLLECTION_NOTE","ColumnName":"part_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COLLECTION_NOTE","ColumnName":"status","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COLLECTION_NOTE","ColumnName":"emission_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COLLECTION_NOTE","ColumnName":"description","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COLLECTION_NOTE","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COLLECTION_NOTE","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COLLECTION_NOTE","ColumnName":"updated_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COLLECTION_NOTE","ColumnName":"updated_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COLLECTION_NOTE","ColumnName":"claim_ref","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COLLECTION_NOTE","ColumnName":"Id_panel","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COLLECTION_NOTE","ColumnName":"Id_currency","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COLLECTION_NOTE","ColumnName":"Reinsurer_name_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COLLECTION_NOTE","ColumnName":"Document_reference","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"id_contract","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"id_previous_contract","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"is_fronting","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"id_counterparty","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"id_currency","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"id_user","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"type_of_business","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"name","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"creation_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"reception_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"inception_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"expiry_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"status","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"fees","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"memo_text","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"underwriting_year_basis","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"is_current","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((1))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"updated_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"updated_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"gross_premium","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"flag","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"cedent_commission","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"net_premium_cedent","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"umr","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"fronting_reference","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"written_share_pct_cedent","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"signed_share_pct_cedent","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT","ColumnName":"Cedent_premium_reference","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_COVERAGE_SELECTION","ColumnName":"id_contract_coverage_selection","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_COVERAGE_SELECTION","ColumnName":"id_contract","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_COVERAGE_SELECTION","ColumnName":"id_coverage_item","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_COVERAGE_SELECTION","ColumnName":"id_slip_template","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_COVERAGE_SELECTION","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_COVERAGE_SELECTION","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_COVERAGE_SELECTION","ColumnName":"updated_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_COVERAGE_SELECTION","ColumnName":"updated_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_COVERAGE_SELECTION","ColumnName":"is_primary","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"(CONVERT([bit],(0)))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_FAC","ColumnName":"id_contract_fac","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_FAC","ColumnName":"id_contract","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_FAC","ColumnName":"sum_insured","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_FAC","ColumnName":"deductible","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_FAC","ColumnName":"premium_rate","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_FAC","ColumnName":"Limit_of_liability","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"id_panel","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"id_contract","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"id_counterparty","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"role","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"written_share_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"signed_share_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"gross_premium","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"brokerage_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"net_premium","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"other_deductions","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"premium_reference","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"Deductible","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"Premium_rate_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"Status","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"(N''Draft'')","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"Tsi","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"Brokerage_iris_amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"Cedent_commission_amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"Cedent_commission_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"Deductible_amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"Deductible_type","TypeName":"nvarchar","TypeSql":"nvarchar(20)","MaxLength":40,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"Deductible_value","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"Limit_of_liability_amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"Limit_of_liability_type","TypeName":"nvarchar","TypeSql":"nvarchar(20)","MaxLength":40,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"Limit_of_liability_value","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_PANEL","ColumnName":"Other_deductions_percentage","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"xol_type","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"treaty_year","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"expiry_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"loss_basis","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"layer_number","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"layer_limit","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"aal","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"mdp","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"renewal_indicator","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"territories_covered","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"territories_excluded","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"event_definition","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"hours_clause","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"epi","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"capacity","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"nb_of_installments","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"adjustable_premium_rate_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"RATE"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"premium_allocation_by_layer","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"installment_payment_date","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"reinstatement_counter","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"id_contract_nonprop","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"id_contract","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"rate_on_line_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"Retention","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"AnnualTreatyCapacity","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"Loading","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"CashLoss","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"IsActive","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((1))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"Version","TypeName":"bigint","TypeSql":"bigint","MaxLength":8,"Precision":19,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"CreatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"CreatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"UpdatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_NONPROP","ColumnName":"UpdatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"capacity","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"epi","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"commission_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"sliding_scale_applicable","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"cash_loss_clause","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"bordereau_frequency","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"pc_applicable","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"pc_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"commission_calculation_basis","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"loss_ratio_min_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"loss_ratio_max_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"commission_min_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"commission_max_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"settlement_frequency","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"premium_payment_terms_days","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"cash_loss_max","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"cash_loss_clause_max_reporting","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"loss_portfolio_entry","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"loss_portfolio_withdrawal","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"premium_portfolio_entry","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"premium_portfolio_withdrawal","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"premium_reserve_retained","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"loss_reserve_retained","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"interest_on_reserve","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"loss_reserve_released","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"premium_reserve_released","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"premium_portfolio_withdrawal_pct","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"loss_portfolio_withdrawal_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"pc_indicator","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"pc_expense_loading","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"RATE"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"pc_loss_ratio_max","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"RATE"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"pc_profit_split_pct","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"pc_calculation_period","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"pc_carry_forward_rules","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"id_contract_treaty_prop","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"id_contract","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"statement_frequency","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"LimitOfLiability","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"ShareBasis","TypeName":"nvarchar","TypeSql":"nvarchar(10)","MaxLength":20,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"(N''Signed'')","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"PremiumBase","TypeName":"nvarchar","TypeSql":"nvarchar(30)","MaxLength":60,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"(N''Premium'')","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"ClaimReserveBase","TypeName":"nvarchar","TypeSql":"nvarchar(30)","MaxLength":60,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"LossRatioBase","TypeName":"nvarchar","TypeSql":"nvarchar(30)","MaxLength":60,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"DeficitYears","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"DeficitUnlimited","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"Version","TypeName":"bigint","TypeSql":"bigint","MaxLength":8,"Precision":19,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"CreatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"CreatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"UpdatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP","ColumnName":"UpdatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP_QUOTA_SHARE","ColumnName":"id_contract_treaty_prop_quota_share","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP_QUOTA_SHARE","ColumnName":"id_contract_treaty_prop","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP_QUOTA_SHARE","ColumnName":"retention_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP_QUOTA_SHARE","ColumnName":"cession_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP_QUOTA_SHARE","ColumnName":"max_capacity","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP_SURPLUS","ColumnName":"id_contract_treaty_prop_surplus","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP_SURPLUS","ColumnName":"id_contract_treaty_prop","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP_SURPLUS","ColumnName":"nb_surplus_lines","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP_SURPLUS","ColumnName":"treaty_line_size_base_retention_unit","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP_SURPLUS","ColumnName":"cedant_retention_amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP_SURPLUS","ColumnName":"max_cession_amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP_SURPLUS","ColumnName":"LimitCapacity","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_TREATY_PROP_SURPLUS","ColumnName":"CoInsurancePct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_UMR_SEQUENCE","ColumnName":"inception_year","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_UMR_SEQUENCE","ColumnName":"contract_type_code","TypeName":"nvarchar","TypeSql":"nvarchar(10)","MaxLength":20,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_UMR_SEQUENCE","ColumnName":"main_cover_code","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_UMR_SEQUENCE","ColumnName":"current_sequence","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_XOL_TERMS","ColumnName":"IdContract","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_XOL_TERMS","ColumnName":"XolType","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_XOL_TERMS","ColumnName":"LossBasis","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_XOL_TERMS","ColumnName":"TreatyYear","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_XOL_TERMS","ColumnName":"TerritoriesExcluded","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_XOL_TERMS","ColumnName":"EventDefinition","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_XOL_TERMS","ColumnName":"EventWindow","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_XOL_TERMS","ColumnName":"Hours","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_XOL_TERMS","ColumnName":"ParticipationShareBasis","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_XOL_TERMS","ColumnName":"Version","TypeName":"bigint","TypeSql":"bigint","MaxLength":8,"Precision":19,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_XOL_TERMS","ColumnName":"CreatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_XOL_TERMS","ColumnName":"CreatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_XOL_TERMS","ColumnName":"UpdatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_XOL_TERMS","ColumnName":"UpdatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CONTRACT_XOL_TERMS","ColumnName":"ActiveLayerId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"id_bank_account","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"id_counterparty","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"id_currency","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"bank_name","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"agency_code","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"rib","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"WIDEN_BANK"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"iban","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"WIDEN_BANK"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"swift_bic","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"WIDEN_BANK"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"account_label","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"is_default","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"is_active","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((1))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"updated_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"updated_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"Bank_city","TypeName":"nvarchar","TypeSql":"nvarchar(150)","MaxLength":300,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"Bank_country","TypeName":"nvarchar","TypeSql":"nvarchar(150)","MaxLength":300,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"Correspondent_bank_name","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"Correspondent_swift_bic","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"WIDEN_BANK"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","ColumnName":"Has_correspondent_bank","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"(CONVERT([bit],(0)))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_CONTACT","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_CONTACT","ColumnName":"CounterpartyId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_CONTACT","ColumnName":"SortOrder","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_CONTACT","ColumnName":"Email","TypeName":"nvarchar","TypeSql":"nvarchar(256)","MaxLength":512,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_CONTACT","ColumnName":"PhoneNumber","TypeName":"nvarchar","TypeSql":"nvarchar(32)","MaxLength":64,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_TYPE_ASSIGNMENT","ColumnName":"CounterpartyId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COUNTERPARTY_TYPE_ASSIGNMENT","ColumnName":"Type","TypeName":"nvarchar","TypeSql":"nvarchar(32)","MaxLength":64,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_ITEM","ColumnName":"id_coverage_item","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_ITEM","ColumnName":"coverage_level","TypeName":"nvarchar","TypeSql":"nvarchar(20)","MaxLength":40,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_ITEM","ColumnName":"coverage_code","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_ITEM","ColumnName":"coverage_name","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_ITEM","ColumnName":"description","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_ITEM","ColumnName":"display_order","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_ITEM","ColumnName":"is_active","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((1))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_ITEM","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_ITEM","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_ITEM","ColumnName":"updated_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_ITEM","ColumnName":"updated_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_RELATION","ColumnName":"id_coverage_relation","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_RELATION","ColumnName":"id_parent_coverage_item","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_RELATION","ColumnName":"id_child_coverage_item","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_RELATION","ColumnName":"relation_type","TypeName":"nvarchar","TypeSql":"nvarchar(20)","MaxLength":40,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_RELATION","ColumnName":"display_order","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_RELATION","ColumnName":"is_mandatory","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_RELATION","ColumnName":"is_active","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((1))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_RELATION","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_RELATION","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_RELATION","ColumnName":"updated_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"COVERAGE_RELATION","ColumnName":"updated_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CURRENCY","ColumnName":"id_currency","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CURRENCY","ColumnName":"currency_code","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CURRENCY","ColumnName":"currency_symbol","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CURRENCY","ColumnName":"name","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CURRENCY","ColumnName":"decimal_places","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CURRENCY","ColumnName":"is_default","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CURRENCY","ColumnName":"is_active","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((1))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"CURRENCY","ColumnName":"country","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"Name","TypeName":"nvarchar","TypeSql":"nvarchar(200)","MaxLength":400,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"Type","TypeName":"nvarchar","TypeSql":"nvarchar(64)","MaxLength":128,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"Email","TypeName":"nvarchar","TypeSql":"nvarchar(256)","MaxLength":512,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"PhoneNumber","TypeName":"nvarchar","TypeSql":"nvarchar(32)","MaxLength":64,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"AddressLine","TypeName":"nvarchar","TypeSql":"nvarchar(256)","MaxLength":512,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"City","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"Country","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"TaxIdentificationNumber","TypeName":"nvarchar","TypeSql":"nvarchar(64)","MaxLength":128,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"IsActive","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"CreatedAtUtc","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"UpdatedAtUtc","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"Activity","TypeName":"nvarchar","TypeSql":"nvarchar(128)","MaxLength":256,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"CedantLegalEntity","TypeName":"nvarchar","TypeSql":"nvarchar(200)","MaxLength":400,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"CommercialRegister","TypeName":"nvarchar","TypeSql":"nvarchar(128)","MaxLength":256,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"ContactName","TypeName":"nvarchar","TypeSql":"nvarchar(200)","MaxLength":400,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"LegacyClientId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"LegacyCompanyCode","TypeName":"nvarchar","TypeSql":"nvarchar(64)","MaxLength":128,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"Observations","TypeName":"nvarchar","TypeSql":"nvarchar(1000)","MaxLength":2000,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"PostalCode","TypeName":"nvarchar","TypeSql":"nvarchar(20)","MaxLength":40,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"Status","TypeName":"nvarchar","TypeSql":"nvarchar(64)","MaxLength":128,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"(N''Active'')","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"Counterparties","ColumnName":"Website","TypeName":"nvarchar","TypeSql":"nvarchar(256)","MaxLength":512,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"id_disbursement","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"id_bank_account","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"id_counterparty","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"id_user","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"case_reference","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"total_amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"commission_retention","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"operation_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"transfer_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"payment_methode","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"signature_status","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"collector_signature_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"financial_officer_signature_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"management_signature_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"description","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"updated_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"updated_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"attachment","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Bank_reference","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Bank_city_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(150)","MaxLength":300,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Bank_country_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(150)","MaxLength":300,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Bank_name_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Cedent_name_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Closed_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Closed_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Contract_name_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Correspondent_bank_name_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Correspondent_swift_bic_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"WIDEN_BANK"},
{"TableName":"DISBURSEMENT","ColumnName":"Currency_code_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(20)","MaxLength":40,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Deductions_snapshot","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Gross_premium_snapshot","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Iban_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"WIDEN_BANK"},
{"TableName":"DISBURSEMENT","ColumnName":"Panel_reference_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Reinsurer_address_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(500)","MaxLength":1000,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Reinsurer_city_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(150)","MaxLength":300,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Reinsurer_country_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(150)","MaxLength":300,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Reinsurer_name_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Reinsurer_tax_id_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Started_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Started_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DISBURSEMENT","ColumnName":"Swift_bic_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"WIDEN_BANK"},
{"TableName":"DISBURSEMENT","ColumnName":"Umr_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"id_document","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"id_contract","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"id_counterparty","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"id_panel","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"id_endorsement","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"document_type","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"document_category","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"title","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"description","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"file_name","TypeName":"nvarchar","TypeSql":"nvarchar(260)","MaxLength":520,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"original_file_name","TypeName":"nvarchar","TypeSql":"nvarchar(260)","MaxLength":520,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"file_extension","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"mime_type","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"storage_provider","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"file_path","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"note_content","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"confidentiality_level","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"status","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"is_active","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((1))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"updated_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"updated_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"File_size","TypeName":"bigint","TypeSql":"bigint","MaxLength":8,"Precision":19,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"id_bank_receipt","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"DOCUMENT_ATTACHMENT","ColumnName":"Id_claim","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"id_endorsement","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"id_original_contract","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"id_contract_new_version","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"legacy_endorsement_id","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"endorsement_number","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"endorsement_type","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"endorsement_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"effective_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"expiry_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"sent_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"sent_to_company_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"reception_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"modified_element","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"reason","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"memo_text","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"updated_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"ENDORSEMENT","ColumnName":"updated_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"id_invoice","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"id_contract","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"id_endorsement","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"legacy_invoice_id","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"invoice_number","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"invoice_type","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"invoice_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"emission_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"end_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"invoice_month","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"net_premium","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"net_premium_in_words","TypeName":"nvarchar","TypeSql":"nvarchar(1000)","MaxLength":2000,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"settlement_method","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"recovery_status","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":"(N''Unsettled'')","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"status","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"label","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"updated_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"updated_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"id_user","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"start_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"Id_counterparty","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"Id_panel","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"Remittance_ref","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"Id_currency","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"Id_receipt_allocation","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"Id_disbursement","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"Gross_premium","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"Idempotency_key","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"Sequence_number","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"processing_mode","TypeName":"nvarchar","TypeSql":"nvarchar(40)","MaxLength":80,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE","ColumnName":"Claim_ref","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_CREDIT_APPLICATION","ColumnName":"id_invoice_credit_application","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_CREDIT_APPLICATION","ColumnName":"id_bank_receipt","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_CREDIT_APPLICATION","ColumnName":"target_invoice_id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_CREDIT_APPLICATION","ColumnName":"avoir_invoice_id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_CREDIT_APPLICATION","ColumnName":"operation_id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_CREDIT_APPLICATION","ColumnName":"amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_CREDIT_APPLICATION","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_CREDIT_APPLICATION","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_CREDIT_APPLICATION","ColumnName":"is_active","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"(CONVERT([bit],(1)))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_NUMBER_SEQUENCE","ColumnName":"invoice_year","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_NUMBER_SEQUENCE","ColumnName":"last_sequence","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_NUMBER_SEQUENCE","ColumnName":"document_type","TypeName":"nvarchar","TypeSql":"nvarchar(10)","MaxLength":20,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"(N''INV'')","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PAIRING_OPERATION","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PAIRING_OPERATION","ColumnName":"ReceiptId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PAIRING_OPERATION","ColumnName":"RequestHash","TypeName":"nvarchar","TypeSql":"nvarchar(64)","MaxLength":128,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PAIRING_OPERATION","ColumnName":"IsActive","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PAIRING_OPERATION","ColumnName":"CreatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PAIRING_OPERATION","ColumnName":"CreatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PAIRING_OPERATION","ColumnName":"TotalAllocated","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PAIRING_OPERATION","ColumnName":"RemainingAmount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PAIRING_OPERATION","ColumnName":"PairingStatus","TypeName":"nvarchar","TypeSql":"nvarchar(32)","MaxLength":64,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PAIRING_OPERATION","ColumnName":"signed_pairing_total","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":"((0.0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PAIRING_OPERATION_LINE","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PAIRING_OPERATION_LINE","ColumnName":"OperationId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PAIRING_OPERATION_LINE","ColumnName":"ReceiptAllocationId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PAIRING_OPERATION_LINE","ColumnName":"RequestedAmount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PANEL_ALLOCATION","ColumnName":"id_invoice_allocation","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PANEL_ALLOCATION","ColumnName":"id_invoice","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PANEL_ALLOCATION","ColumnName":"id_panel","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PANEL_ALLOCATION","ColumnName":"id_counterparty","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PANEL_ALLOCATION","ColumnName":"reinsurer_name_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PANEL_ALLOCATION","ColumnName":"signed_share_pct_snapshot","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PANEL_ALLOCATION","ColumnName":"allocation_ratio","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PANEL_ALLOCATION","ColumnName":"gross_premium","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PANEL_ALLOCATION","ColumnName":"cedent_commission_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PANEL_ALLOCATION","ColumnName":"cedent_commission_amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PANEL_ALLOCATION","ColumnName":"brokerage_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PANEL_ALLOCATION","ColumnName":"brokerage_amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PANEL_ALLOCATION","ColumnName":"other_deductions","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PANEL_ALLOCATION","ColumnName":"net_amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PANEL_ALLOCATION","ColumnName":"currency_code_snapshot","TypeName":"nvarchar","TypeSql":"nvarchar(20)","MaxLength":40,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PANEL_ALLOCATION","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"INVOICE_PANEL_ALLOCATION","ColumnName":"other_deductions_percentage","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"IRIS_BANK_ACCOUNT","ColumnName":"id_iris_bank_account","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"IRIS_BANK_ACCOUNT","ColumnName":"bank_name","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"IRIS_BANK_ACCOUNT","ColumnName":"id_currency","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"IRIS_BANK_ACCOUNT","ColumnName":"iban","TypeName":"nvarchar","TypeSql":"nvarchar(34)","MaxLength":68,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"IRIS_BANK_ACCOUNT","ColumnName":"bic_swift","TypeName":"nvarchar","TypeSql":"nvarchar(11)","MaxLength":22,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"IRIS_BANK_ACCOUNT","ColumnName":"display_order","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"IRIS_BANK_ACCOUNT","ColumnName":"is_active","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"(CONVERT([bit],(1)))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"IRIS_BANK_ACCOUNT","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"IRIS_BANK_ACCOUNT","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"IRIS_BANK_ACCOUNT","ColumnName":"updated_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"IRIS_BANK_ACCOUNT","ColumnName":"updated_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"IRIS_BANK_ACCOUNT","ColumnName":"account_holder","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"IRIS_BANK_ACCOUNT","ColumnName":"domiciliation","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"IRIS_BANK_ACCOUNT","ColumnName":"rib","TypeName":"nvarchar","TypeSql":"nvarchar(64)","MaxLength":128,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"NOTIFICATION","ColumnName":"id_notification","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"NOTIFICATION","ColumnName":"recipient_user_id","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"NOTIFICATION","ColumnName":"notification_type","TypeName":"nvarchar","TypeSql":"nvarchar(64)","MaxLength":128,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"NOTIFICATION","ColumnName":"Title","TypeName":"nvarchar","TypeSql":"nvarchar(200)","MaxLength":400,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"NOTIFICATION","ColumnName":"Message","TypeName":"nvarchar","TypeSql":"nvarchar(1000)","MaxLength":2000,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"NOTIFICATION","ColumnName":"entity_type","TypeName":"nvarchar","TypeSql":"nvarchar(64)","MaxLength":128,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"NOTIFICATION","ColumnName":"entity_id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"NOTIFICATION","ColumnName":"is_read","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"(CONVERT([bit],(0)))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"NOTIFICATION","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"NOTIFICATION","ColumnName":"read_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"NOTIFICATION","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"NOTIFICATION","ColumnName":"recipient_role","TypeName":"nvarchar","TypeSql":"nvarchar(64)","MaxLength":128,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"NOTIFICATION","ColumnName":"target_route","TypeName":"nvarchar","TypeSql":"nvarchar(255)","MaxLength":510,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"NOTIFICATION","ColumnName":"closing_id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"OUTGOING_CLOSING","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"OUTGOING_CLOSING","ColumnName":"Reference","TypeName":"nvarchar","TypeSql":"nvarchar(80)","MaxLength":160,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"OUTGOING_CLOSING","ColumnName":"IdCounterparty","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"OUTGOING_CLOSING","ColumnName":"IdCurrency","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"OUTGOING_CLOSING","ColumnName":"IssuedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"OUTGOING_CLOSING","ColumnName":"CreatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"OUTGOING_CLOSING","ColumnName":"IsActive","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"OUTGOING_CLOSING","ColumnName":"TotalAmount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"OUTGOING_CLOSING","ColumnName":"TotalInWords","TypeName":"nvarchar","TypeSql":"nvarchar(1000)","MaxLength":2000,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"OUTGOING_CLOSING","ColumnName":"PdfContent","TypeName":"varbinary","TypeSql":"varbinary(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"OUTGOING_CLOSING","ColumnName":"IdDisbursement","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"OUTGOING_CLOSING","ColumnName":"Status","TypeName":"nvarchar","TypeSql":"nvarchar(40)","MaxLength":80,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"(N''AwaitingFinanceDisbursement'')","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"OUTGOING_CLOSING_LINE","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"OUTGOING_CLOSING_LINE","ColumnName":"ClosingId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"OUTGOING_CLOSING_LINE","ColumnName":"RemittanceId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"OUTGOING_CLOSING_LINE","ColumnName":"IsActive","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"OUTGOING_CLOSING_LINE","ColumnName":"PayableAmount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"premium_ref","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"id_contract","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"id_user","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"id_counterparty","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"closing_information","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"id_currency","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"status","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"operation_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"transfer_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"confirmation","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"validation","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"signature_status","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"collector_signature_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"financial_officer_signature_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"management_signature_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"updated_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"updated_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PREMIUM_REF","ColumnName":"attachment","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT","ColumnName":"PropId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT","ColumnName":"OriginStatementId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT","ColumnName":"OriginPeriodStart","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT","ColumnName":"OriginPeriodEnd","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT","ColumnName":"ExpiresOn","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT","ColumnName":"OriginalAmount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT","ColumnName":"RemainingAmount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT","ColumnName":"ConsumedAmount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT","ColumnName":"IsAt100Percent","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT","ColumnName":"Status","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT","ColumnName":"CreatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT","ColumnName":"CreatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT","ColumnName":"UpdatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT","ColumnName":"UpdatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT_USE","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT_USE","ColumnName":"DeficitId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT_USE","ColumnName":"StatementId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT_USE","ColumnName":"Amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT_USE","ColumnName":"CreatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_DEFICIT_USE","ColumnName":"CreatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_FREQUENCY","ColumnName":"PropId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_FREQUENCY","ColumnName":"Frequency","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_FREQUENCY","ColumnName":"StatementDelayUnit","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_FREQUENCY","ColumnName":"StatementDelay","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_FREQUENCY","ColumnName":"SettlementDelayUnit","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_FREQUENCY","ColumnName":"SettlementDelay","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_FREQUENCY","ColumnName":"CreatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_FREQUENCY","ColumnName":"CreatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_FREQUENCY","ColumnName":"UpdatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_FREQUENCY","ColumnName":"UpdatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_CONFIG","ColumnName":"PropId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_CONFIG","ColumnName":"Kind","TypeName":"nvarchar","TypeSql":"nvarchar(10)","MaxLength":20,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_CONFIG","ColumnName":"RatePct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_CONFIG","ColumnName":"ReleaseTiming","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_CONFIG","ColumnName":"InterestPct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_CONFIG","ColumnName":"TaxPct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_CONFIG","ColumnName":"CreatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_CONFIG","ColumnName":"CreatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_CONFIG","ColumnName":"UpdatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_CONFIG","ColumnName":"UpdatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_RELEASE","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_RELEASE","ColumnName":"StatementId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_RELEASE","ColumnName":"RetentionId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_RELEASE","ColumnName":"Amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_RELEASE","ColumnName":"InterestAmount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_RELEASE","ColumnName":"TaxAmount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_RELEASE","ColumnName":"ValueSource","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_RELEASE","ColumnName":"CreatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RESERVE_RELEASE","ColumnName":"CreatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"StatementId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"Kind","TypeName":"nvarchar","TypeSql":"nvarchar(10)","MaxLength":20,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"BaseAmount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"CalculatedAmount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"ValueSource","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"RatePct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"OriginalAmount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"ReleasedAmount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"IsAt100Percent","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"ReleaseTiming","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"DueStatementNumber","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"DuePeriodStart","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"RetainedOn","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"InterestPct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"TaxPct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"Status","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"CreatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"CreatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"UpdatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_RETAINED_RESERVE","ColumnName":"UpdatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"PropId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"Number","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"PeriodStart","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"PeriodEnd","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"ExpectedStatementDate","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"ExpectedSettlementDate","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"ReceivingDate","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"DraftReceivingDate","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"SettledDate","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"Status","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"IsAt100Percent","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"AppliedShareBasis","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"AppliedSharePct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"TotalCredit","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"TotalDebit","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"Balance","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"ShareAmount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"AmountAt100Percent","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"CalculationInputs","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"CalculationBreakdown","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"LastReminderAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"ReminderIntervalDays","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"PremiumReference","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"ClosingIssueDate","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"CreatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"CreatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"UpdatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT","ColumnName":"UpdatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT_ENTRY","ColumnName":"StatementId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT_ENTRY","ColumnName":"Code","TypeName":"nvarchar","TypeSql":"nvarchar(40)","MaxLength":80,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT_ENTRY","ColumnName":"Amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT_ENTRY","ColumnName":"IsManualOverride","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT_ENTRY","ColumnName":"ValueSource","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT_ENTRY","ColumnName":"CreatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT_ENTRY","ColumnName":"CreatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT_ENTRY","ColumnName":"UpdatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"PROP_STATEMENT_ENTRY","ColumnName":"UpdatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"RECEIPT_ALLOCATION","ColumnName":"id_receipt_allocation","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"RECEIPT_ALLOCATION","ColumnName":"target_type","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"RECEIPT_ALLOCATION","ColumnName":"premium_ref","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"RECEIPT_ALLOCATION","ColumnName":"allocated_amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"RECEIPT_ALLOCATION","ColumnName":"id_currency","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"RECEIPT_ALLOCATION","ColumnName":"exchange_rate","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"RECEIPT_ALLOCATION","ColumnName":"paired_net_commission","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"RECEIPT_ALLOCATION","ColumnName":"paired_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"RECEIPT_ALLOCATION","ColumnName":"id_user","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"RECEIPT_ALLOCATION","ColumnName":"claim_ref","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"RECEIPT_ALLOCATION","ColumnName":"id_bank_receipt","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"RECEIPT_ALLOCATION","ColumnName":"Id_panel","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"RECEIPT_ALLOCATION","ColumnName":"Id_contract","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"RECEIPT_ALLOCATION","ColumnName":"id_invoice","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"RECEIPT_ALLOCATION","ColumnName":"is_active","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"(CONVERT([bit],(1)))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"remittance_ref","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"id_disbursement","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"source_type","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"premium_ref","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"claim_ref","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"id_panel","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"id_counterparty","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"part_pct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"premium_signed_line","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"deductions","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"net_premium_due","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"net_payable_amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"id_currency","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"description","TypeName":"nvarchar","TypeSql":"nvarchar(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"closing_issued_date","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"status","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"signature_status","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"created_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"created_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"updated_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"updated_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"Id_receipt_allocation","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"Confirmed_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"Confirmed_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"id_invoice_allocation","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"is_active","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"(CONVERT([bit],(1)))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"beneficiary_type","TypeName":"nvarchar","TypeSql":"nvarchar(24)","MaxLength":48,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"source_invoice_id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"Id_collection_note","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"ProportionalStatementId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"ProportionalBrokerageAmount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"ProportionalOtherDeductions","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"ProportionalValidated","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((0))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"REMITTANCE_REF","ColumnName":"ProportionalBrokeragePct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"SLIP_TEMPLATE","ColumnName":"id_slip_template","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"SLIP_TEMPLATE","ColumnName":"id_coverage_item","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"SLIP_TEMPLATE","ColumnName":"version_number","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((1))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"SLIP_TEMPLATE","ColumnName":"original_file_name","TypeName":"nvarchar","TypeSql":"nvarchar(260)","MaxLength":520,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"SLIP_TEMPLATE","ColumnName":"file_extension","TypeName":"nvarchar","TypeSql":"nvarchar(10)","MaxLength":20,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"SLIP_TEMPLATE","ColumnName":"mime_type","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"SLIP_TEMPLATE","ColumnName":"file_size_bytes","TypeName":"bigint","TypeSql":"bigint","MaxLength":8,"Precision":19,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"SLIP_TEMPLATE","ColumnName":"file_content","TypeName":"varbinary","TypeSql":"varbinary(max)","MaxLength":-1,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"SLIP_TEMPLATE","ColumnName":"sha256_hash","TypeName":"nchar","TypeSql":"nchar(64)","MaxLength":128,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"SLIP_TEMPLATE","ColumnName":"is_current","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((1))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"SLIP_TEMPLATE","ColumnName":"is_active","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((1))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"SLIP_TEMPLATE","ColumnName":"uploaded_at","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":"(sysutcdatetime())","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"SLIP_TEMPLATE","ColumnName":"uploaded_by","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"UserLoginAudits","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"UserLoginAudits","ColumnName":"UserId","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"UserLoginAudits","ColumnName":"EmailOrUsername","TypeName":"nvarchar","TypeSql":"nvarchar(256)","MaxLength":512,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"UserLoginAudits","ColumnName":"Succeeded","TypeName":"bit","TypeSql":"bit","MaxLength":1,"Precision":1,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"UserLoginAudits","ColumnName":"FailureReason","TypeName":"nvarchar","TypeSql":"nvarchar(200)","MaxLength":400,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"UserLoginAudits","ColumnName":"IpAddress","TypeName":"nvarchar","TypeSql":"nvarchar(64)","MaxLength":128,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"UserLoginAudits","ColumnName":"UserAgent","TypeName":"nvarchar","TypeSql":"nvarchar(512)","MaxLength":1024,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"UserLoginAudits","ColumnName":"CreatedAtUtc","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"UserLoginAudits","ColumnName":"EventType","TypeName":"nvarchar","TypeSql":"nvarchar(30)","MaxLength":60,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"(''LoginSuccessful'')","Policy":"LOGIN_EVENT_TYPE","Allowed":"EXACT"},
{"TableName":"UserLoginAudits","ColumnName":"SessionId","TypeName":"uniqueidentifier","TypeSql":"uniqueidentifier","MaxLength":16,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"UserLoginAudits","ColumnName":"ActorUserId","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_INSTALLMENT","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_INSTALLMENT","ColumnName":"LayerId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_INSTALLMENT","ColumnName":"Sequence","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_INSTALLMENT","ColumnName":"ExpectedSettlementDate","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_INSTALLMENT","ColumnName":"Amount","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_INSTALLMENT","ColumnName":"SettlementDate","TypeName":"date","TypeSql":"date","MaxLength":3,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_INSTALLMENT","ColumnName":"CreatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_INSTALLMENT","ColumnName":"CreatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_INSTALLMENT","ColumnName":"UpdatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_INSTALLMENT","ColumnName":"UpdatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_INSTALLMENT","ColumnName":"LastReminderAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_INSTALLMENT","ColumnName":"ReminderIntervalDays","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":"((15))","Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ACTIVATION","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ACTIVATION","ColumnName":"IdContract","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ACTIVATION","ColumnName":"LayerId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ACTIVATION","ColumnName":"PreviousLayerId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ACTIVATION","ColumnName":"ActivatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ACTIVATION","ColumnName":"ActivatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ADJUSTMENT","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ADJUSTMENT","ColumnName":"LayerId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ADJUSTMENT","ColumnName":"ContractVersion","TypeName":"bigint","TypeSql":"bigint","MaxLength":8,"Precision":19,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ADJUSTMENT","ColumnName":"LayerVersion","TypeName":"bigint","TypeSql":"bigint","MaxLength":8,"Precision":19,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ADJUSTMENT","ColumnName":"Epi","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ADJUSTMENT","ColumnName":"AchievedPremium","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ADJUSTMENT","ColumnName":"AdjustableRatePct","TypeName":"decimal","TypeSql":"decimal(19,8)","MaxLength":9,"Precision":19,"Scale":8,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ADJUSTMENT","ColumnName":"Mdp","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ADJUSTMENT","ColumnName":"Loading","TypeName":"nvarchar","TypeSql":"nvarchar(100)","MaxLength":200,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ADJUSTMENT","ColumnName":"GrossAdjustedPremium","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ADJUSTMENT","ColumnName":"AdditionalPremium","TypeName":"decimal","TypeSql":"decimal(19,4)","MaxLength":9,"Precision":19,"Scale":4,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ADJUSTMENT","ColumnName":"CurrencyCode","TypeName":"nvarchar","TypeSql":"nvarchar(20)","MaxLength":40,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ADJUSTMENT","ColumnName":"CurrencyDecimalPlaces","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ADJUSTMENT","ColumnName":"CreatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_LAYER_ADJUSTMENT","ColumnName":"CreatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_REINSTATEMENT","ColumnName":"Id","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":true,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_REINSTATEMENT","ColumnName":"LayerId","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_REINSTATEMENT","ColumnName":"Sequence","TypeName":"int","TypeSql":"int","MaxLength":4,"Precision":10,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_REINSTATEMENT","ColumnName":"Condition","TypeName":"nvarchar","TypeSql":"nvarchar(50)","MaxLength":100,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_REINSTATEMENT","ColumnName":"CreatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_REINSTATEMENT","ColumnName":"CreatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":false,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_REINSTATEMENT","ColumnName":"UpdatedAt","TypeName":"datetime2","TypeSql":"datetime2(7)","MaxLength":8,"Precision":27,"Scale":7,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"},
{"TableName":"XOL_REINSTATEMENT","ColumnName":"UpdatedBy","TypeName":"nvarchar","TypeSql":"nvarchar(450)","MaxLength":900,"Precision":0,"Scale":0,"Nullable":true,"Identity":false,"DefaultSql":null,"Policy":"ADD","Allowed":"EXACT"}
]') WITH (TableName sysname,ColumnName sysname,TypeName sysname,TypeSql nvarchar(100),MaxLength int,Precision int,Scale int,Nullable bit,IdentityFlag bit '$.Identity',DefaultSql nvarchar(max),Policy nvarchar(30),Allowed nvarchar(30));
INSERT #Keys
SELECT * FROM OPENJSON(N'[
{"TableName":"AUTH_SESSION","Name":"PK_AUTH_SESSION","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"AVOIR_REFUND_SETTLEMENT","Name":"PK_AVOIR_REFUND_SETTLEMENT","Keys":"[id_avoir_refund_settlement]","GroupKeys":"[id_avoir_refund_settlement]"},
{"TableName":"AspNetRoleClaims","Name":"PK_AspNetRoleClaims","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"AspNetRoles","Name":"PK_AspNetRoles","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"AspNetUserClaims","Name":"PK_AspNetUserClaims","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"AspNetUserLogins","Name":"PK_AspNetUserLogins","Keys":"[LoginProvider],[ProviderKey]","GroupKeys":"[LoginProvider],[ProviderKey]"},
{"TableName":"AspNetUserRoles","Name":"PK_AspNetUserRoles","Keys":"[UserId],[RoleId]","GroupKeys":"[UserId],[RoleId]"},
{"TableName":"AspNetUserTokens","Name":"PK_AspNetUserTokens","Keys":"[UserId],[LoginProvider],[Name]","GroupKeys":"[UserId],[LoginProvider],[Name]"},
{"TableName":"AspNetUsers","Name":"PK_AspNetUsers","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"BANK_RECEIPT","Name":"PK_BANK_RECEIPT","Keys":"[id_bank_receipt]","GroupKeys":"[id_bank_receipt]"},
{"TableName":"CLAIM","Name":"PK_CLAIM","Keys":"[claim_ref]","GroupKeys":"[claim_ref]"},
{"TableName":"COLLECTION_NOTE","Name":"PK_COLLECTION_NOTE","Keys":"[id_collection_note]","GroupKeys":"[id_collection_note]"},
{"TableName":"CONTRACT","Name":"PK_CONTRACT","Keys":"[id_contract]","GroupKeys":"[id_contract]"},
{"TableName":"CONTRACT_COVERAGE_SELECTION","Name":"PK_CONTRACT_COVERAGE_SELECTION","Keys":"[id_contract_coverage_selection]","GroupKeys":"[id_contract_coverage_selection]"},
{"TableName":"CONTRACT_FAC","Name":"PK_CONTRACT_FAC","Keys":"[id_contract_fac]","GroupKeys":"[id_contract_fac]"},
{"TableName":"CONTRACT_PANEL","Name":"PK_CONTRACT_PANEL","Keys":"[id_panel]","GroupKeys":"[id_panel]"},
{"TableName":"CONTRACT_TREATY_NONPROP","Name":"PK_CONTRACT_TREATY_NONPROP","Keys":"[id_contract_nonprop]","GroupKeys":"[id_contract_nonprop]"},
{"TableName":"CONTRACT_TREATY_PROP","Name":"PK_CONTRACT_TREATY_PROP","Keys":"[id_contract_treaty_prop]","GroupKeys":"[id_contract_treaty_prop]"},
{"TableName":"CONTRACT_TREATY_PROP_QUOTA_SHARE","Name":"PK_CONTRACT_TREATY_PROP_QUOTA_SHARE","Keys":"[id_contract_treaty_prop_quota_share]","GroupKeys":"[id_contract_treaty_prop_quota_share]"},
{"TableName":"CONTRACT_TREATY_PROP_SURPLUS","Name":"PK_CONTRACT_TREATY_PROP_SURPLUS","Keys":"[id_contract_treaty_prop_surplus]","GroupKeys":"[id_contract_treaty_prop_surplus]"},
{"TableName":"CONTRACT_UMR_SEQUENCE","Name":"PK_CONTRACT_UMR_SEQUENCE","Keys":"[inception_year],[contract_type_code],[main_cover_code]","GroupKeys":"[inception_year],[contract_type_code],[main_cover_code]"},
{"TableName":"CONTRACT_XOL_TERMS","Name":"PK_CONTRACT_XOL_TERMS","Keys":"[IdContract]","GroupKeys":"[IdContract]"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","Name":"PK_COUNTERPARTY_BANK_ACCOUNT","Keys":"[id_bank_account]","GroupKeys":"[id_bank_account]"},
{"TableName":"COUNTERPARTY_CONTACT","Name":"PK_COUNTERPARTY_CONTACT","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"COUNTERPARTY_TYPE_ASSIGNMENT","Name":"PK_COUNTERPARTY_TYPE_ASSIGNMENT","Keys":"[CounterpartyId],[Type]","GroupKeys":"[CounterpartyId],[Type]"},
{"TableName":"COVERAGE_ITEM","Name":"PK_COVERAGE_ITEM","Keys":"[id_coverage_item]","GroupKeys":"[id_coverage_item]"},
{"TableName":"COVERAGE_RELATION","Name":"PK_COVERAGE_RELATION","Keys":"[id_coverage_relation]","GroupKeys":"[id_coverage_relation]"},
{"TableName":"CURRENCY","Name":"PK_CURRENCY","Keys":"[id_currency]","GroupKeys":"[id_currency]"},
{"TableName":"Counterparties","Name":"PK_Counterparties","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"DISBURSEMENT","Name":"PK_DISBURSEMENT","Keys":"[id_disbursement]","GroupKeys":"[id_disbursement]"},
{"TableName":"DOCUMENT_ATTACHMENT","Name":"PK_DOCUMENT_ATTACHMENT","Keys":"[id_document]","GroupKeys":"[id_document]"},
{"TableName":"ENDORSEMENT","Name":"PK_ENDORSEMENT","Keys":"[id_endorsement]","GroupKeys":"[id_endorsement]"},
{"TableName":"INVOICE","Name":"PK_INVOICE","Keys":"[id_invoice]","GroupKeys":"[id_invoice]"},
{"TableName":"INVOICE_CREDIT_APPLICATION","Name":"PK_INVOICE_CREDIT_APPLICATION","Keys":"[id_invoice_credit_application]","GroupKeys":"[id_invoice_credit_application]"},
{"TableName":"INVOICE_NUMBER_SEQUENCE","Name":"PK_INVOICE_NUMBER_SEQUENCE","Keys":"[invoice_year],[document_type]","GroupKeys":"[invoice_year],[document_type]"},
{"TableName":"INVOICE_PAIRING_OPERATION","Name":"PK_INVOICE_PAIRING_OPERATION","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"INVOICE_PAIRING_OPERATION_LINE","Name":"PK_INVOICE_PAIRING_OPERATION_LINE","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"INVOICE_PANEL_ALLOCATION","Name":"PK_INVOICE_PANEL_ALLOCATION","Keys":"[id_invoice_allocation]","GroupKeys":"[id_invoice_allocation]"},
{"TableName":"IRIS_BANK_ACCOUNT","Name":"PK_IRIS_BANK_ACCOUNT","Keys":"[id_iris_bank_account]","GroupKeys":"[id_iris_bank_account]"},
{"TableName":"NOTIFICATION","Name":"PK_NOTIFICATION","Keys":"[id_notification]","GroupKeys":"[id_notification]"},
{"TableName":"OUTGOING_CLOSING","Name":"PK_OUTGOING_CLOSING","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"OUTGOING_CLOSING_LINE","Name":"PK_OUTGOING_CLOSING_LINE","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"PREMIUM_REF","Name":"PK_PREMIUM_REF","Keys":"[premium_ref]","GroupKeys":"[premium_ref]"},
{"TableName":"PROP_DEFICIT","Name":"PK_PROP_DEFICIT","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"PROP_DEFICIT_USE","Name":"PK_PROP_DEFICIT_USE","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"PROP_FREQUENCY","Name":"PK_PROP_FREQUENCY","Keys":"[PropId]","GroupKeys":"[PropId]"},
{"TableName":"PROP_RESERVE_CONFIG","Name":"PK_PROP_RESERVE_CONFIG","Keys":"[PropId],[Kind]","GroupKeys":"[PropId],[Kind]"},
{"TableName":"PROP_RESERVE_RELEASE","Name":"PK_PROP_RESERVE_RELEASE","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"PROP_RETAINED_RESERVE","Name":"PK_PROP_RETAINED_RESERVE","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"PROP_STATEMENT","Name":"PK_PROP_STATEMENT","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"PROP_STATEMENT_ENTRY","Name":"PK_PROP_STATEMENT_ENTRY","Keys":"[StatementId],[Code]","GroupKeys":"[StatementId],[Code]"},
{"TableName":"RECEIPT_ALLOCATION","Name":"PK_RECEIPT_ALLOCATION","Keys":"[id_receipt_allocation]","GroupKeys":"[id_receipt_allocation]"},
{"TableName":"REMITTANCE_REF","Name":"PK_REMITTANCE_REF","Keys":"[remittance_ref]","GroupKeys":"[remittance_ref]"},
{"TableName":"SLIP_TEMPLATE","Name":"PK_SLIP_TEMPLATE","Keys":"[id_slip_template]","GroupKeys":"[id_slip_template]"},
{"TableName":"UserLoginAudits","Name":"PK_UserLoginAudits","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"XOL_INSTALLMENT","Name":"PK_XOL_INSTALLMENT","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"XOL_LAYER_ACTIVATION","Name":"PK_XOL_LAYER_ACTIVATION","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"XOL_LAYER_ADJUSTMENT","Name":"PK_XOL_LAYER_ADJUSTMENT","Keys":"[Id]","GroupKeys":"[Id]"},
{"TableName":"XOL_REINSTATEMENT","Name":"PK_XOL_REINSTATEMENT","Keys":"[Id]","GroupKeys":"[Id]"}
]') WITH (TableName sysname,Name sysname,Keys nvarchar(max),GroupKeys nvarchar(max));
INSERT #Indexes
SELECT * FROM OPENJSON(N'[
{"TableName":"AUTH_SESSION","Name":"IX_AUTH_SESSION_LastActivityAtUtc","Keys":"[LastActivityAtUtc]","GroupKeys":"[LastActivityAtUtc]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"AUTH_SESSION","Name":"IX_AUTH_SESSION_LoginAtUtc","Keys":"[LoginAtUtc]","GroupKeys":"[LoginAtUtc]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"AUTH_SESSION","Name":"IX_AUTH_SESSION_RevokedAtUtc","Keys":"[RevokedAtUtc]","GroupKeys":"[RevokedAtUtc]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"AUTH_SESSION","Name":"IX_AUTH_SESSION_SessionIdentifier","Keys":"[SessionIdentifier]","GroupKeys":"[SessionIdentifier]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"AUTH_SESSION","Name":"IX_AUTH_SESSION_Status_ExpiresAtUtc","Keys":"[Status],[ExpiresAtUtc]","GroupKeys":"[Status],[ExpiresAtUtc]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"AUTH_SESSION","Name":"IX_AUTH_SESSION_UserId_LoginAtUtc","Keys":"[UserId],[LoginAtUtc]","GroupKeys":"[UserId],[LoginAtUtc]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"AVOIR_REFUND_SETTLEMENT","Name":"IX_AVOIR_REFUND_SETTLEMENT_avoir_active","Keys":"[avoir_invoice_id],[is_active]","GroupKeys":"[avoir_invoice_id],[is_active]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"AVOIR_REFUND_SETTLEMENT","Name":"IX_AVOIR_REFUND_SETTLEMENT_created_by","Keys":"[created_by]","GroupKeys":"[created_by]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"AVOIR_REFUND_SETTLEMENT","Name":"IX_AVOIR_REFUND_SETTLEMENT_id_bank_receipt","Keys":"[id_bank_receipt]","GroupKeys":"[id_bank_receipt]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"AVOIR_REFUND_SETTLEMENT","Name":"IX_AVOIR_REFUND_SETTLEMENT_id_remittance_ref","Keys":"[id_remittance_ref]","GroupKeys":"[id_remittance_ref]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"AVOIR_REFUND_SETTLEMENT","Name":"UX_AVOIR_REFUND_SETTLEMENT_idempotency_key","Keys":"[idempotency_key]","GroupKeys":"[idempotency_key]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"AspNetRoleClaims","Name":"IX_AspNetRoleClaims_RoleId","Keys":"[RoleId]","GroupKeys":"[RoleId]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"AspNetRoles","Name":"RoleNameIndex","Keys":"[NormalizedName]","GroupKeys":"[NormalizedName]","IsUnique":true,"Filter":"([NormalizedName] IS NOT NULL)","Includes":""},
{"TableName":"AspNetUserClaims","Name":"IX_AspNetUserClaims_UserId","Keys":"[UserId]","GroupKeys":"[UserId]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"AspNetUserLogins","Name":"IX_AspNetUserLogins_UserId","Keys":"[UserId]","GroupKeys":"[UserId]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"AspNetUserRoles","Name":"IX_AspNetUserRoles_RoleId","Keys":"[RoleId]","GroupKeys":"[RoleId]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"AspNetUsers","Name":"EmailIndex","Keys":"[NormalizedEmail]","GroupKeys":"[NormalizedEmail]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"AspNetUsers","Name":"UserNameIndex","Keys":"[NormalizedUserName]","GroupKeys":"[NormalizedUserName]","IsUnique":true,"Filter":"([NormalizedUserName] IS NOT NULL)","Includes":""},
{"TableName":"BANK_RECEIPT","Name":"IX_BANK_RECEIPT_id_counterparty","Keys":"[id_counterparty]","GroupKeys":"[id_counterparty]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"CLAIM","Name":"IX_CLAIM_id_contract","Keys":"[id_contract]","GroupKeys":"[id_contract]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"CLAIM","Name":"IX_CLAIM_status","Keys":"[status]","GroupKeys":"[status]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"CLAIM","Name":"UX_CLAIM_number","Keys":"[claim_number]","GroupKeys":"[claim_number]","IsUnique":true,"Filter":"([Claim_number] IS NOT NULL)","Includes":""},
{"TableName":"COLLECTION_NOTE","Name":"IX_COLLECTION_NOTE_Id_currency","Keys":"[Id_currency]","GroupKeys":"[Id_currency]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"COLLECTION_NOTE","Name":"IX_COLLECTION_NOTE_Id_panel","Keys":"[Id_panel]","GroupKeys":"[Id_panel]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"COLLECTION_NOTE","Name":"UX_COLLECTION_NOTE_claim_panel","Keys":"[id_claim],[Id_panel]","GroupKeys":"[id_claim],[Id_panel]","IsUnique":true,"Filter":"([Id_panel] IS NOT NULL)","Includes":""},
{"TableName":"COLLECTION_NOTE","Name":"UX_COLLECTION_NOTE_reference","Keys":"[Document_reference]","GroupKeys":"[Document_reference]","IsUnique":true,"Filter":"([Document_reference] IS NOT NULL)","Includes":""},
{"TableName":"CONTRACT","Name":"IX_CONTRACT_dates","Keys":"[inception_date],[expiry_date]","GroupKeys":"[inception_date],[expiry_date]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"CONTRACT","Name":"IX_CONTRACT_id_counterparty","Keys":"[id_counterparty]","GroupKeys":"[id_counterparty]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"CONTRACT","Name":"IX_CONTRACT_status","Keys":"[status]","GroupKeys":"[status]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"CONTRACT","Name":"UX_CONTRACT_UMR","Keys":"[umr]","GroupKeys":"[umr]","IsUnique":true,"Filter":"([Umr] IS NOT NULL)","Includes":""},
{"TableName":"CONTRACT_COVERAGE_SELECTION","Name":"IX_CONTRACT_COVERAGE_SELECTION_contract","Keys":"[id_contract]","GroupKeys":"[id_contract]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"CONTRACT_COVERAGE_SELECTION","Name":"UQ_CONTRACT_COVERAGE_SELECTION_contract_item","Keys":"[id_contract],[id_coverage_item]","GroupKeys":"[id_contract],[id_coverage_item]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"CONTRACT_FAC","Name":"UQ_CONTRACT_FAC_contract","Keys":"[id_contract]","GroupKeys":"[id_contract]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"CONTRACT_PANEL","Name":"IX_CONTRACT_PANEL_id_contract","Keys":"[id_contract]","GroupKeys":"[id_contract]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"CONTRACT_TREATY_NONPROP","Name":"UQ_CONTRACT_TREATY_NONPROP_contract_layer","Keys":"[id_contract],[layer_number]","GroupKeys":"[id_contract],[layer_number]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"CONTRACT_TREATY_PROP","Name":"UQ_CONTRACT_TREATY_PROP_contract","Keys":"[id_contract]","GroupKeys":"[id_contract]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"CONTRACT_TREATY_PROP_QUOTA_SHARE","Name":"UQ_PROP_QUOTA_parent","Keys":"[id_contract_treaty_prop]","GroupKeys":"[id_contract_treaty_prop]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"CONTRACT_TREATY_PROP_SURPLUS","Name":"UQ_PROP_SURPLUS_parent","Keys":"[id_contract_treaty_prop]","GroupKeys":"[id_contract_treaty_prop]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"CONTRACT_XOL_TERMS","Name":"IX_XOL_ACTIVE_LAYER","Keys":"[ActiveLayerId]","GroupKeys":"[ActiveLayerId]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","Name":"UX_COUNTERPARTY_BANK_ACCOUNT_default_currency","Keys":"[id_counterparty],[id_currency]","GroupKeys":"[id_counterparty],[id_currency]","IsUnique":true,"Filter":"([Is_active]=(1) AND [Is_default]=(1))","Includes":""},
{"TableName":"COUNTERPARTY_CONTACT","Name":"IX_COUNTERPARTY_CONTACT_CounterpartyId_SortOrder","Keys":"[CounterpartyId],[SortOrder]","GroupKeys":"[CounterpartyId],[SortOrder]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"COUNTERPARTY_TYPE_ASSIGNMENT","Name":"IX_COUNTERPARTY_TYPE_ASSIGNMENT_Type","Keys":"[Type]","GroupKeys":"[Type]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"COVERAGE_ITEM","Name":"IX_COVERAGE_ITEM_level_active","Keys":"[coverage_level],[is_active]","GroupKeys":"[coverage_level],[is_active]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"COVERAGE_ITEM","Name":"IX_COVERAGE_ITEM_name","Keys":"[coverage_name]","GroupKeys":"[coverage_name]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"COVERAGE_ITEM","Name":"UQ_COVERAGE_ITEM_code","Keys":"[coverage_code]","GroupKeys":"[coverage_code]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"COVERAGE_RELATION","Name":"IX_COVERAGE_RELATION_child","Keys":"[id_child_coverage_item],[is_active]","GroupKeys":"[id_child_coverage_item],[is_active]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"COVERAGE_RELATION","Name":"IX_COVERAGE_RELATION_parent","Keys":"[id_parent_coverage_item],[relation_type],[is_active]","GroupKeys":"[id_parent_coverage_item],[relation_type],[is_active]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"COVERAGE_RELATION","Name":"UQ_COVERAGE_RELATION_parent_child_type","Keys":"[id_parent_coverage_item],[id_child_coverage_item],[relation_type]","GroupKeys":"[id_parent_coverage_item],[id_child_coverage_item],[relation_type]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"Counterparties","Name":"IX_Counterparties_LegacyClientId","Keys":"[LegacyClientId]","GroupKeys":"[LegacyClientId]","IsUnique":true,"Filter":"([LegacyClientId] IS NOT NULL)","Includes":""},
{"TableName":"Counterparties","Name":"IX_Counterparties_LegacyCompanyCode","Keys":"[LegacyCompanyCode]","GroupKeys":"[LegacyCompanyCode]","IsUnique":true,"Filter":"([LegacyCompanyCode] IS NOT NULL)","Includes":""},
{"TableName":"DISBURSEMENT","Name":"IX_DISBURSEMENT_id_counterparty","Keys":"[id_counterparty]","GroupKeys":"[id_counterparty]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"DOCUMENT_ATTACHMENT","Name":"IX_DOCUMENT_ATTACHMENT_id_bank_receipt","Keys":"[id_bank_receipt]","GroupKeys":"[id_bank_receipt]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"DOCUMENT_ATTACHMENT","Name":"IX_DOCUMENT_ATTACHMENT_Id_claim","Keys":"[Id_claim]","GroupKeys":"[Id_claim]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"DOCUMENT_ATTACHMENT","Name":"IX_DOCUMENT_ATTACHMENT_id_contract","Keys":"[id_contract]","GroupKeys":"[id_contract]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"INVOICE","Name":"IX_INVOICE_id_contract","Keys":"[id_contract]","GroupKeys":"[id_contract]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"INVOICE","Name":"IX_INVOICE_Id_counterparty","Keys":"[Id_counterparty]","GroupKeys":"[Id_counterparty]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"INVOICE","Name":"IX_INVOICE_Id_currency","Keys":"[Id_currency]","GroupKeys":"[Id_currency]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"INVOICE","Name":"IX_INVOICE_Id_panel","Keys":"[Id_panel]","GroupKeys":"[Id_panel]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"INVOICE","Name":"IX_INVOICE_id_receipt_allocation","Keys":"[Id_receipt_allocation]","GroupKeys":"[Id_receipt_allocation]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"INVOICE","Name":"IX_INVOICE_Remittance_ref","Keys":"[Remittance_ref]","GroupKeys":"[Remittance_ref]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"INVOICE","Name":"UX_INVOICE_claim","Keys":"[Claim_ref]","GroupKeys":"[Claim_ref]","IsUnique":true,"Filter":"([Claim_ref] IS NOT NULL)","Includes":""},
{"TableName":"INVOICE","Name":"UX_INVOICE_id_disbursement","Keys":"[Id_disbursement]","GroupKeys":"[Id_disbursement]","IsUnique":true,"Filter":"([Id_disbursement] IS NOT NULL)","Includes":""},
{"TableName":"INVOICE","Name":"UX_INVOICE_idempotency_key","Keys":"[Idempotency_key]","GroupKeys":"[Idempotency_key]","IsUnique":true,"Filter":"([Idempotency_key] IS NOT NULL)","Includes":""},
{"TableName":"INVOICE","Name":"UX_INVOICE_invoice_number","Keys":"[invoice_number]","GroupKeys":"[invoice_number]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"INVOICE_CREDIT_APPLICATION","Name":"IX_INVOICE_CREDIT_APPLICATION_avoir_invoice_id","Keys":"[avoir_invoice_id]","GroupKeys":"[avoir_invoice_id]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"INVOICE_CREDIT_APPLICATION","Name":"IX_INVOICE_CREDIT_APPLICATION_id_bank_receipt","Keys":"[id_bank_receipt]","GroupKeys":"[id_bank_receipt]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"INVOICE_CREDIT_APPLICATION","Name":"IX_INVOICE_CREDIT_APPLICATION_target_invoice_id","Keys":"[target_invoice_id]","GroupKeys":"[target_invoice_id]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"INVOICE_CREDIT_APPLICATION","Name":"UX_INVOICE_CREDIT_APPLICATION_operation_target_avoir","Keys":"[operation_id],[target_invoice_id],[avoir_invoice_id]","GroupKeys":"[operation_id],[target_invoice_id],[avoir_invoice_id]","IsUnique":true,"Filter":"([operation_id] IS NOT NULL)","Includes":""},
{"TableName":"INVOICE_PAIRING_OPERATION","Name":"IX_INVOICE_PAIRING_OPERATION_CreatedBy","Keys":"[CreatedBy]","GroupKeys":"[CreatedBy]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"INVOICE_PAIRING_OPERATION","Name":"IX_INVOICE_PAIRING_OPERATION_ReceiptId_RequestHash","Keys":"[ReceiptId],[RequestHash]","GroupKeys":"[ReceiptId],[RequestHash]","IsUnique":true,"Filter":"([IsActive]=(1))","Includes":""},
{"TableName":"INVOICE_PAIRING_OPERATION_LINE","Name":"IX_INVOICE_PAIRING_OPERATION_LINE_OperationId_ReceiptAllocationId","Keys":"[OperationId],[ReceiptAllocationId]","GroupKeys":"[OperationId],[ReceiptAllocationId]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"INVOICE_PAIRING_OPERATION_LINE","Name":"IX_INVOICE_PAIRING_OPERATION_LINE_ReceiptAllocationId","Keys":"[ReceiptAllocationId]","GroupKeys":"[ReceiptAllocationId]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"INVOICE_PANEL_ALLOCATION","Name":"IX_INVOICE_PANEL_ALLOCATION_id_counterparty","Keys":"[id_counterparty]","GroupKeys":"[id_counterparty]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"INVOICE_PANEL_ALLOCATION","Name":"IX_INVOICE_PANEL_ALLOCATION_id_panel","Keys":"[id_panel]","GroupKeys":"[id_panel]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"INVOICE_PANEL_ALLOCATION","Name":"UX_INVOICE_PANEL_ALLOCATION_invoice_panel","Keys":"[id_invoice],[id_panel]","GroupKeys":"[id_invoice],[id_panel]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"IRIS_BANK_ACCOUNT","Name":"IX_IRIS_BANK_ACCOUNT_id_currency","Keys":"[id_currency]","GroupKeys":"[id_currency]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"IRIS_BANK_ACCOUNT","Name":"IX_IRIS_BANK_ACCOUNT_is_active","Keys":"[is_active]","GroupKeys":"[is_active]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"NOTIFICATION","Name":"IX_NOTIFICATION_closing_id","Keys":"[closing_id]","GroupKeys":"[closing_id]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"NOTIFICATION","Name":"IX_NOTIFICATION_recipient_read","Keys":"[recipient_user_id],[is_read]","GroupKeys":"[recipient_user_id],[is_read]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"OUTGOING_CLOSING","Name":"IX_OUTGOING_CLOSING_CreatedBy","Keys":"[CreatedBy]","GroupKeys":"[CreatedBy]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"OUTGOING_CLOSING","Name":"IX_OUTGOING_CLOSING_IdCounterparty","Keys":"[IdCounterparty]","GroupKeys":"[IdCounterparty]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"OUTGOING_CLOSING","Name":"IX_OUTGOING_CLOSING_IdCurrency","Keys":"[IdCurrency]","GroupKeys":"[IdCurrency]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"OUTGOING_CLOSING","Name":"IX_OUTGOING_CLOSING_IdDisbursement","Keys":"[IdDisbursement]","GroupKeys":"[IdDisbursement]","IsUnique":true,"Filter":"([IdDisbursement] IS NOT NULL)","Includes":""},
{"TableName":"OUTGOING_CLOSING","Name":"IX_OUTGOING_CLOSING_Reference","Keys":"[Reference]","GroupKeys":"[Reference]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"OUTGOING_CLOSING_LINE","Name":"IX_OUTGOING_CLOSING_LINE_ClosingId_RemittanceId","Keys":"[ClosingId],[RemittanceId]","GroupKeys":"[ClosingId],[RemittanceId]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"OUTGOING_CLOSING_LINE","Name":"IX_OUTGOING_CLOSING_LINE_RemittanceId","Keys":"[RemittanceId]","GroupKeys":"[RemittanceId]","IsUnique":true,"Filter":"([IsActive]=(1))","Includes":""},
{"TableName":"PROP_DEFICIT","Name":"IX_PROP_DEFICIT_OriginStatementId","Keys":"[OriginStatementId]","GroupKeys":"[OriginStatementId]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"PROP_DEFICIT","Name":"IX_PROP_DEFICIT_PropId","Keys":"[PropId]","GroupKeys":"[PropId]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"PROP_DEFICIT_USE","Name":"IX_PROP_DEFICIT_USE_DeficitId_StatementId","Keys":"[DeficitId],[StatementId]","GroupKeys":"[DeficitId],[StatementId]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"PROP_DEFICIT_USE","Name":"IX_PROP_DEFICIT_USE_StatementId","Keys":"[StatementId]","GroupKeys":"[StatementId]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"PROP_RESERVE_RELEASE","Name":"IX_PROP_RESERVE_RELEASE_RetentionId","Keys":"[RetentionId]","GroupKeys":"[RetentionId]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"PROP_RESERVE_RELEASE","Name":"IX_PROP_RESERVE_RELEASE_StatementId","Keys":"[StatementId]","GroupKeys":"[StatementId]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"PROP_RETAINED_RESERVE","Name":"IX_PROP_RETAINED_RESERVE_StatementId_Kind","Keys":"[StatementId],[Kind]","GroupKeys":"[StatementId],[Kind]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"PROP_STATEMENT","Name":"IX_PROP_STATEMENT_PropId_Number","Keys":"[PropId],[Number]","GroupKeys":"[PropId],[Number]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"RECEIPT_ALLOCATION","Name":"IX_RECEIPT_ALLOCATION_Id_contract","Keys":"[Id_contract]","GroupKeys":"[Id_contract]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"RECEIPT_ALLOCATION","Name":"IX_RECEIPT_ALLOCATION_id_invoice","Keys":"[id_invoice]","GroupKeys":"[id_invoice]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"RECEIPT_ALLOCATION","Name":"IX_RECEIPT_ALLOCATION_Id_panel","Keys":"[Id_panel]","GroupKeys":"[Id_panel]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"RECEIPT_ALLOCATION","Name":"UX_RECEIPT_ALLOCATION_active_claim","Keys":"[claim_ref]","GroupKeys":"[claim_ref]","IsUnique":true,"Filter":"([Claim_ref] IS NOT NULL AND [is_active]=(1))","Includes":""},
{"TableName":"RECEIPT_ALLOCATION","Name":"UX_RECEIPT_ALLOCATION_receipt_invoice","Keys":"[id_bank_receipt],[id_invoice]","GroupKeys":"[id_bank_receipt],[id_invoice]","IsUnique":true,"Filter":"([id_invoice] IS NOT NULL AND [is_active]=(1))","Includes":""},
{"TableName":"REMITTANCE_REF","Name":"IX_REMITTANCE_REF_id_invoice_allocation","Keys":"[id_invoice_allocation]","GroupKeys":"[id_invoice_allocation]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"REMITTANCE_REF","Name":"IX_REMITTANCE_REF_Id_receipt_allocation","Keys":"[Id_receipt_allocation]","GroupKeys":"[Id_receipt_allocation]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"REMITTANCE_REF","Name":"IX_REMITTANCE_REF_source_invoice_id","Keys":"[source_invoice_id]","GroupKeys":"[source_invoice_id]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"REMITTANCE_REF","Name":"UX_PROP_CLOSING_statement_panel","Keys":"[ProportionalStatementId],[id_panel]","GroupKeys":"[ProportionalStatementId],[id_panel]","IsUnique":true,"Filter":"([ProportionalStatementId] IS NOT NULL AND [is_active]=(1))","Includes":""},
{"TableName":"REMITTANCE_REF","Name":"UX_REMITTANCE_REF_active_claim_panel","Keys":"[claim_ref],[id_panel]","GroupKeys":"[claim_ref],[id_panel]","IsUnique":true,"Filter":"([Claim_ref] IS NOT NULL AND [Is_active]=(1))","Includes":""},
{"TableName":"REMITTANCE_REF","Name":"UX_REMITTANCE_REF_collection_note","Keys":"[Id_collection_note]","GroupKeys":"[Id_collection_note]","IsUnique":true,"Filter":"([Id_collection_note] IS NOT NULL)","Includes":""},
{"TableName":"REMITTANCE_REF","Name":"UX_REMITTANCE_REF_source_allocation_panel","Keys":"[Id_receipt_allocation],[source_invoice_id],[id_invoice_allocation],[id_panel]","GroupKeys":"[Id_receipt_allocation],[source_invoice_id],[id_invoice_allocation],[id_panel]","IsUnique":true,"Filter":"([source_invoice_id] IS NOT NULL AND [id_invoice_allocation] IS NOT NULL AND [Id_panel] IS NOT NULL)","Includes":""},
{"TableName":"SLIP_TEMPLATE","Name":"UQ_SLIP_TEMPLATE_id_item","Keys":"[id_slip_template],[id_coverage_item]","GroupKeys":"[id_slip_template],[id_coverage_item]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"SLIP_TEMPLATE","Name":"UQ_SLIP_TEMPLATE_item_version","Keys":"[id_coverage_item],[version_number]","GroupKeys":"[id_coverage_item],[version_number]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"SLIP_TEMPLATE","Name":"UX_SLIP_TEMPLATE_current","Keys":"[id_coverage_item]","GroupKeys":"[id_coverage_item]","IsUnique":true,"Filter":"([is_current]=(1) AND [is_active]=(1))","Includes":""},
{"TableName":"UserLoginAudits","Name":"IX_UserLoginAudits_CreatedAtUtc_EventType","Keys":"[CreatedAtUtc],[EventType]","GroupKeys":"[CreatedAtUtc],[EventType]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"UserLoginAudits","Name":"IX_UserLoginAudits_SessionId_CreatedAtUtc","Keys":"[SessionId],[CreatedAtUtc]","GroupKeys":"[SessionId],[CreatedAtUtc]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"UserLoginAudits","Name":"IX_UserLoginAudits_UserId","Keys":"[UserId]","GroupKeys":"[UserId]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"UserLoginAudits","Name":"IX_UserLoginAudits_UserId_CreatedAtUtc","Keys":"[UserId],[CreatedAtUtc]","GroupKeys":"[UserId],[CreatedAtUtc]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"XOL_INSTALLMENT","Name":"IX_XOL_INSTALLMENT_REMINDERS","Keys":"[SettlementDate],[LastReminderAt]","GroupKeys":"[SettlementDate],[LastReminderAt]","IsUnique":false,"Filter":null,"Includes":"[LayerId],[ReminderIntervalDays]"},
{"TableName":"XOL_INSTALLMENT","Name":"IX_XolInstallment_LayerId_Sequence","Keys":"[LayerId],[Sequence]","GroupKeys":"[LayerId],[Sequence]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"XOL_LAYER_ACTIVATION","Name":"IX_XOL_ACTIVATION_LAYER","Keys":"[LayerId]","GroupKeys":"[LayerId]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"XOL_LAYER_ACTIVATION","Name":"IX_XOL_ACTIVATION_PREVIOUS","Keys":"[PreviousLayerId]","GroupKeys":"[PreviousLayerId]","IsUnique":false,"Filter":null,"Includes":""},
{"TableName":"XOL_LAYER_ACTIVATION","Name":"UX_XOL_ACTIVATION_CONTRACT_LAYER","Keys":"[IdContract],[LayerId]","GroupKeys":"[IdContract],[LayerId]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"XOL_LAYER_ADJUSTMENT","Name":"UX_XOL_ADJUSTMENT_LAYER_VERSION","Keys":"[LayerId],[ContractVersion]","GroupKeys":"[LayerId],[ContractVersion]","IsUnique":true,"Filter":null,"Includes":""},
{"TableName":"XOL_REINSTATEMENT","Name":"IX_XolReinstatement_LayerId_Sequence","Keys":"[LayerId],[Sequence]","GroupKeys":"[LayerId],[Sequence]","IsUnique":true,"Filter":null,"Includes":""}
]') WITH (TableName sysname,Name sysname,Keys nvarchar(max),GroupKeys nvarchar(max),IsUnique bit,Filter nvarchar(max),Includes nvarchar(max));
INSERT #Fks
SELECT * FROM OPENJSON(N'[
{"TableName":"AUTH_SESSION","Name":"FK_AUTH_SESSION_AspNetUsers_RevokedByUserId","Keys":"[RevokedByUserId]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[RevokedByUserId]","NotNull":"c.[RevokedByUserId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"AUTH_SESSION","Name":"FK_AUTH_SESSION_AspNetUsers_UserId","Keys":"[UserId]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[UserId]","NotNull":"c.[UserId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"AVOIR_REFUND_SETTLEMENT","Name":"FK_AVOIR_REFUND_SETTLEMENT_avoir_invoice","Keys":"[avoir_invoice_id]","Target":"INVOICE","TargetKeys":"[id_invoice]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_invoice]=c.[avoir_invoice_id]","NotNull":"c.[avoir_invoice_id] IS NOT NULL","ParentFirst":"id_invoice"},
{"TableName":"AVOIR_REFUND_SETTLEMENT","Name":"FK_AVOIR_REFUND_SETTLEMENT_bank_receipt","Keys":"[id_bank_receipt]","Target":"BANK_RECEIPT","TargetKeys":"[id_bank_receipt]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_bank_receipt]=c.[id_bank_receipt]","NotNull":"c.[id_bank_receipt] IS NOT NULL","ParentFirst":"id_bank_receipt"},
{"TableName":"AVOIR_REFUND_SETTLEMENT","Name":"FK_AVOIR_REFUND_SETTLEMENT_created_by","Keys":"[created_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[created_by]","NotNull":"c.[created_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"AVOIR_REFUND_SETTLEMENT","Name":"FK_AVOIR_REFUND_SETTLEMENT_remittance","Keys":"[id_remittance_ref]","Target":"REMITTANCE_REF","TargetKeys":"[remittance_ref]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[remittance_ref]=c.[id_remittance_ref]","NotNull":"c.[id_remittance_ref] IS NOT NULL","ParentFirst":"remittance_ref"},
{"TableName":"AspNetRoleClaims","Name":"FK_AspNetRoleClaims_AspNetRoles_RoleId","Keys":"[RoleId]","Target":"AspNetRoles","TargetKeys":"[Id]","DeleteAction":"CASCADE","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[RoleId]","NotNull":"c.[RoleId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"AspNetUserClaims","Name":"FK_AspNetUserClaims_AspNetUsers_UserId","Keys":"[UserId]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"CASCADE","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[UserId]","NotNull":"c.[UserId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"AspNetUserLogins","Name":"FK_AspNetUserLogins_AspNetUsers_UserId","Keys":"[UserId]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"CASCADE","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[UserId]","NotNull":"c.[UserId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"AspNetUserRoles","Name":"FK_AspNetUserRoles_AspNetRoles_RoleId","Keys":"[RoleId]","Target":"AspNetRoles","TargetKeys":"[Id]","DeleteAction":"CASCADE","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[RoleId]","NotNull":"c.[RoleId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"AspNetUserRoles","Name":"FK_AspNetUserRoles_AspNetUsers_UserId","Keys":"[UserId]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"CASCADE","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[UserId]","NotNull":"c.[UserId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"AspNetUserTokens","Name":"FK_AspNetUserTokens_AspNetUsers_UserId","Keys":"[UserId]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"CASCADE","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[UserId]","NotNull":"c.[UserId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"BANK_RECEIPT","Name":"FK_BANK_RECEIPT_created_by_USER","Keys":"[created_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[created_by]","NotNull":"c.[created_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"BANK_RECEIPT","Name":"FK_BANK_RECEIPT_id_bank_account","Keys":"[id_bank_account]","Target":"COUNTERPARTY_BANK_ACCOUNT","TargetKeys":"[id_bank_account]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_bank_account]=c.[id_bank_account]","NotNull":"c.[id_bank_account] IS NOT NULL","ParentFirst":"id_bank_account"},
{"TableName":"BANK_RECEIPT","Name":"FK_BANK_RECEIPT_id_counterparty","Keys":"[id_counterparty]","Target":"Counterparties","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[id_counterparty]","NotNull":"c.[id_counterparty] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"BANK_RECEIPT","Name":"FK_BANK_RECEIPT_id_currency","Keys":"[id_currency]","Target":"CURRENCY","TargetKeys":"[id_currency]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_currency]=c.[id_currency]","NotNull":"c.[id_currency] IS NOT NULL","ParentFirst":"id_currency"},
{"TableName":"BANK_RECEIPT","Name":"FK_BANK_RECEIPT_updated_by_USER","Keys":"[updated_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[updated_by]","NotNull":"c.[updated_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"CLAIM","Name":"FK_CLAIM_created_by_USER","Keys":"[created_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[created_by]","NotNull":"c.[created_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"CLAIM","Name":"FK_CLAIM_id_contract","Keys":"[id_contract]","Target":"CONTRACT","TargetKeys":"[id_contract]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract]=c.[id_contract]","NotNull":"c.[id_contract] IS NOT NULL","ParentFirst":"id_contract"},
{"TableName":"CLAIM","Name":"FK_CLAIM_id_currency","Keys":"[id_currency]","Target":"CURRENCY","TargetKeys":"[id_currency]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_currency]=c.[id_currency]","NotNull":"c.[id_currency] IS NOT NULL","ParentFirst":"id_currency"},
{"TableName":"CLAIM","Name":"FK_CLAIM_id_user_USER","Keys":"[id_user]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[id_user]","NotNull":"c.[id_user] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"CLAIM","Name":"FK_CLAIM_updated_by_USER","Keys":"[updated_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[updated_by]","NotNull":"c.[updated_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"COLLECTION_NOTE","Name":"FK_COLLECTION_NOTE_claim_ref","Keys":"[claim_ref]","Target":"CLAIM","TargetKeys":"[claim_ref]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[claim_ref]=c.[claim_ref]","NotNull":"c.[claim_ref] IS NOT NULL","ParentFirst":"claim_ref"},
{"TableName":"COLLECTION_NOTE","Name":"FK_COLLECTION_NOTE_CONTRACT_PANEL_Id_panel","Keys":"[Id_panel]","Target":"CONTRACT_PANEL","TargetKeys":"[id_panel]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_panel]=c.[Id_panel]","NotNull":"c.[Id_panel] IS NOT NULL","ParentFirst":"id_panel"},
{"TableName":"COLLECTION_NOTE","Name":"FK_COLLECTION_NOTE_created_by_USER","Keys":"[created_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[created_by]","NotNull":"c.[created_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"COLLECTION_NOTE","Name":"FK_COLLECTION_NOTE_CURRENCY_Id_currency","Keys":"[Id_currency]","Target":"CURRENCY","TargetKeys":"[id_currency]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_currency]=c.[Id_currency]","NotNull":"c.[Id_currency] IS NOT NULL","ParentFirst":"id_currency"},
{"TableName":"COLLECTION_NOTE","Name":"FK_COLLECTION_NOTE_id_claim","Keys":"[id_claim]","Target":"CLAIM","TargetKeys":"[claim_ref]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[claim_ref]=c.[id_claim]","NotNull":"c.[id_claim] IS NOT NULL","ParentFirst":"claim_ref"},
{"TableName":"COLLECTION_NOTE","Name":"FK_COLLECTION_NOTE_id_counterparty","Keys":"[id_counterparty]","Target":"Counterparties","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[id_counterparty]","NotNull":"c.[id_counterparty] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"COLLECTION_NOTE","Name":"FK_COLLECTION_NOTE_updated_by_USER","Keys":"[updated_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[updated_by]","NotNull":"c.[updated_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"CONTRACT","Name":"FK_CONTRACT_created_by_USER","Keys":"[created_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[created_by]","NotNull":"c.[created_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"CONTRACT","Name":"FK_CONTRACT_id_counterparty","Keys":"[id_counterparty]","Target":"Counterparties","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[id_counterparty]","NotNull":"c.[id_counterparty] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"CONTRACT","Name":"FK_CONTRACT_id_currency","Keys":"[id_currency]","Target":"CURRENCY","TargetKeys":"[id_currency]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_currency]=c.[id_currency]","NotNull":"c.[id_currency] IS NOT NULL","ParentFirst":"id_currency"},
{"TableName":"CONTRACT","Name":"FK_CONTRACT_id_previous_contract","Keys":"[id_previous_contract]","Target":"CONTRACT","TargetKeys":"[id_contract]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract]=c.[id_previous_contract]","NotNull":"c.[id_previous_contract] IS NOT NULL","ParentFirst":"id_contract"},
{"TableName":"CONTRACT","Name":"FK_CONTRACT_id_user_USER","Keys":"[id_user]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[id_user]","NotNull":"c.[id_user] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"CONTRACT","Name":"FK_CONTRACT_updated_by_USER","Keys":"[updated_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[updated_by]","NotNull":"c.[updated_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"CONTRACT_COVERAGE_SELECTION","Name":"FK_CONTRACT_COVERAGE_SELECTION_contract","Keys":"[id_contract]","Target":"CONTRACT","TargetKeys":"[id_contract]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract]=c.[id_contract]","NotNull":"c.[id_contract] IS NOT NULL","ParentFirst":"id_contract"},
{"TableName":"CONTRACT_COVERAGE_SELECTION","Name":"FK_CONTRACT_COVERAGE_SELECTION_created_by_USER","Keys":"[created_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[created_by]","NotNull":"c.[created_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"CONTRACT_COVERAGE_SELECTION","Name":"FK_CONTRACT_COVERAGE_SELECTION_item","Keys":"[id_coverage_item]","Target":"COVERAGE_ITEM","TargetKeys":"[id_coverage_item]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_coverage_item]=c.[id_coverage_item]","NotNull":"c.[id_coverage_item] IS NOT NULL","ParentFirst":"id_coverage_item"},
{"TableName":"CONTRACT_COVERAGE_SELECTION","Name":"FK_CONTRACT_COVERAGE_SELECTION_slip_item","Keys":"[id_slip_template],[id_coverage_item]","Target":"SLIP_TEMPLATE","TargetKeys":"[id_slip_template],[id_coverage_item]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_slip_template]=c.[id_slip_template] AND p.[id_coverage_item]=c.[id_coverage_item]","NotNull":"c.[id_slip_template] IS NOT NULL AND c.[id_coverage_item] IS NOT NULL","ParentFirst":"id_slip_template"},
{"TableName":"CONTRACT_COVERAGE_SELECTION","Name":"FK_CONTRACT_COVERAGE_SELECTION_updated_by_USER","Keys":"[updated_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[updated_by]","NotNull":"c.[updated_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"CONTRACT_FAC","Name":"FK_CONTRACT_FAC_id_contract","Keys":"[id_contract]","Target":"CONTRACT","TargetKeys":"[id_contract]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract]=c.[id_contract]","NotNull":"c.[id_contract] IS NOT NULL","ParentFirst":"id_contract"},
{"TableName":"CONTRACT_PANEL","Name":"FK_CONTRACT_PANEL_id_contract","Keys":"[id_contract]","Target":"CONTRACT","TargetKeys":"[id_contract]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract]=c.[id_contract]","NotNull":"c.[id_contract] IS NOT NULL","ParentFirst":"id_contract"},
{"TableName":"CONTRACT_PANEL","Name":"FK_CONTRACT_PANEL_id_counterparty","Keys":"[id_counterparty]","Target":"Counterparties","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[id_counterparty]","NotNull":"c.[id_counterparty] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"CONTRACT_TREATY_NONPROP","Name":"FK_CONTRACT_TREATY_NONPROP_id_contract","Keys":"[id_contract]","Target":"CONTRACT","TargetKeys":"[id_contract]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract]=c.[id_contract]","NotNull":"c.[id_contract] IS NOT NULL","ParentFirst":"id_contract"},
{"TableName":"CONTRACT_TREATY_PROP","Name":"FK_CONTRACT_TREATY_PROP_id_contract","Keys":"[id_contract]","Target":"CONTRACT","TargetKeys":"[id_contract]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract]=c.[id_contract]","NotNull":"c.[id_contract] IS NOT NULL","ParentFirst":"id_contract"},
{"TableName":"CONTRACT_TREATY_PROP_QUOTA_SHARE","Name":"FK_CONTRACT_TREATY_PROP_QUOTA_SHARE_id_contract_treaty_prop","Keys":"[id_contract_treaty_prop]","Target":"CONTRACT_TREATY_PROP","TargetKeys":"[id_contract_treaty_prop]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract_treaty_prop]=c.[id_contract_treaty_prop]","NotNull":"c.[id_contract_treaty_prop] IS NOT NULL","ParentFirst":"id_contract_treaty_prop"},
{"TableName":"CONTRACT_TREATY_PROP_SURPLUS","Name":"FK_CONTRACT_TREATY_PROP_SURPLUS_id_contract_treaty_prop","Keys":"[id_contract_treaty_prop]","Target":"CONTRACT_TREATY_PROP","TargetKeys":"[id_contract_treaty_prop]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract_treaty_prop]=c.[id_contract_treaty_prop]","NotNull":"c.[id_contract_treaty_prop] IS NOT NULL","ParentFirst":"id_contract_treaty_prop"},
{"TableName":"CONTRACT_XOL_TERMS","Name":"FK_CONTRACT_XOL_TERMS_CONTRACT","Keys":"[IdContract]","Target":"CONTRACT","TargetKeys":"[id_contract]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract]=c.[IdContract]","NotNull":"c.[IdContract] IS NOT NULL","ParentFirst":"id_contract"},
{"TableName":"CONTRACT_XOL_TERMS","Name":"FK_XOL_ACTIVE_LAYER","Keys":"[ActiveLayerId]","Target":"CONTRACT_TREATY_NONPROP","TargetKeys":"[id_contract_nonprop]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract_nonprop]=c.[ActiveLayerId]","NotNull":"c.[ActiveLayerId] IS NOT NULL","ParentFirst":"id_contract_nonprop"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","Name":"FK_COUNTERPARTY_BANK_ACCOUNT_created_by_USER","Keys":"[created_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[created_by]","NotNull":"c.[created_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","Name":"FK_COUNTERPARTY_BANK_ACCOUNT_id_counterparty","Keys":"[id_counterparty]","Target":"Counterparties","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[id_counterparty]","NotNull":"c.[id_counterparty] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","Name":"FK_COUNTERPARTY_BANK_ACCOUNT_id_currency","Keys":"[id_currency]","Target":"CURRENCY","TargetKeys":"[id_currency]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_currency]=c.[id_currency]","NotNull":"c.[id_currency] IS NOT NULL","ParentFirst":"id_currency"},
{"TableName":"COUNTERPARTY_BANK_ACCOUNT","Name":"FK_COUNTERPARTY_BANK_ACCOUNT_updated_by_USER","Keys":"[updated_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[updated_by]","NotNull":"c.[updated_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"COUNTERPARTY_CONTACT","Name":"FK_COUNTERPARTY_CONTACT_Counterparties_CounterpartyId","Keys":"[CounterpartyId]","Target":"Counterparties","TargetKeys":"[Id]","DeleteAction":"CASCADE","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[CounterpartyId]","NotNull":"c.[CounterpartyId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"COUNTERPARTY_TYPE_ASSIGNMENT","Name":"FK_COUNTERPARTY_TYPE_ASSIGNMENT_Counterparty","Keys":"[CounterpartyId]","Target":"Counterparties","TargetKeys":"[Id]","DeleteAction":"CASCADE","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[CounterpartyId]","NotNull":"c.[CounterpartyId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"COVERAGE_ITEM","Name":"FK_COVERAGE_ITEM_created_by_USER","Keys":"[created_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[created_by]","NotNull":"c.[created_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"COVERAGE_ITEM","Name":"FK_COVERAGE_ITEM_updated_by_USER","Keys":"[updated_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[updated_by]","NotNull":"c.[updated_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"COVERAGE_RELATION","Name":"FK_COVERAGE_RELATION_child","Keys":"[id_child_coverage_item]","Target":"COVERAGE_ITEM","TargetKeys":"[id_coverage_item]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_coverage_item]=c.[id_child_coverage_item]","NotNull":"c.[id_child_coverage_item] IS NOT NULL","ParentFirst":"id_coverage_item"},
{"TableName":"COVERAGE_RELATION","Name":"FK_COVERAGE_RELATION_created_by_USER","Keys":"[created_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[created_by]","NotNull":"c.[created_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"COVERAGE_RELATION","Name":"FK_COVERAGE_RELATION_parent","Keys":"[id_parent_coverage_item]","Target":"COVERAGE_ITEM","TargetKeys":"[id_coverage_item]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_coverage_item]=c.[id_parent_coverage_item]","NotNull":"c.[id_parent_coverage_item] IS NOT NULL","ParentFirst":"id_coverage_item"},
{"TableName":"COVERAGE_RELATION","Name":"FK_COVERAGE_RELATION_updated_by_USER","Keys":"[updated_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[updated_by]","NotNull":"c.[updated_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"DISBURSEMENT","Name":"FK_DISBURSEMENT_created_by_USER","Keys":"[created_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[created_by]","NotNull":"c.[created_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"DISBURSEMENT","Name":"FK_DISBURSEMENT_id_bank_account","Keys":"[id_bank_account]","Target":"COUNTERPARTY_BANK_ACCOUNT","TargetKeys":"[id_bank_account]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_bank_account]=c.[id_bank_account]","NotNull":"c.[id_bank_account] IS NOT NULL","ParentFirst":"id_bank_account"},
{"TableName":"DISBURSEMENT","Name":"FK_DISBURSEMENT_id_counterparty","Keys":"[id_counterparty]","Target":"Counterparties","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[id_counterparty]","NotNull":"c.[id_counterparty] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"DISBURSEMENT","Name":"FK_DISBURSEMENT_id_user_USER","Keys":"[id_user]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[id_user]","NotNull":"c.[id_user] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"DISBURSEMENT","Name":"FK_DISBURSEMENT_updated_by_USER","Keys":"[updated_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[updated_by]","NotNull":"c.[updated_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"DOCUMENT_ATTACHMENT","Name":"FK_DOCUMENT_ATTACHMENT_CLAIM","Keys":"[Id_claim]","Target":"CLAIM","TargetKeys":"[claim_ref]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[claim_ref]=c.[Id_claim]","NotNull":"c.[Id_claim] IS NOT NULL","ParentFirst":"claim_ref"},
{"TableName":"DOCUMENT_ATTACHMENT","Name":"FK_DOCUMENT_ATTACHMENT_created_by_USER","Keys":"[created_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[created_by]","NotNull":"c.[created_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"DOCUMENT_ATTACHMENT","Name":"FK_DOCUMENT_ATTACHMENT_id_bank_receipt","Keys":"[id_bank_receipt]","Target":"BANK_RECEIPT","TargetKeys":"[id_bank_receipt]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_bank_receipt]=c.[id_bank_receipt]","NotNull":"c.[id_bank_receipt] IS NOT NULL","ParentFirst":"id_bank_receipt"},
{"TableName":"DOCUMENT_ATTACHMENT","Name":"FK_DOCUMENT_ATTACHMENT_id_contract","Keys":"[id_contract]","Target":"CONTRACT","TargetKeys":"[id_contract]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract]=c.[id_contract]","NotNull":"c.[id_contract] IS NOT NULL","ParentFirst":"id_contract"},
{"TableName":"DOCUMENT_ATTACHMENT","Name":"FK_DOCUMENT_ATTACHMENT_id_counterparty","Keys":"[id_counterparty]","Target":"Counterparties","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[id_counterparty]","NotNull":"c.[id_counterparty] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"DOCUMENT_ATTACHMENT","Name":"FK_DOCUMENT_ATTACHMENT_id_endorsement","Keys":"[id_endorsement]","Target":"ENDORSEMENT","TargetKeys":"[id_endorsement]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_endorsement]=c.[id_endorsement]","NotNull":"c.[id_endorsement] IS NOT NULL","ParentFirst":"id_endorsement"},
{"TableName":"DOCUMENT_ATTACHMENT","Name":"FK_DOCUMENT_ATTACHMENT_id_panel","Keys":"[id_panel]","Target":"CONTRACT_PANEL","TargetKeys":"[id_panel]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_panel]=c.[id_panel]","NotNull":"c.[id_panel] IS NOT NULL","ParentFirst":"id_panel"},
{"TableName":"DOCUMENT_ATTACHMENT","Name":"FK_DOCUMENT_ATTACHMENT_updated_by_USER","Keys":"[updated_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[updated_by]","NotNull":"c.[updated_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"ENDORSEMENT","Name":"FK_ENDORSEMENT_created_by_USER","Keys":"[created_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[created_by]","NotNull":"c.[created_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"ENDORSEMENT","Name":"FK_ENDORSEMENT_id_contract_new_version","Keys":"[id_contract_new_version]","Target":"CONTRACT","TargetKeys":"[id_contract]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract]=c.[id_contract_new_version]","NotNull":"c.[id_contract_new_version] IS NOT NULL","ParentFirst":"id_contract"},
{"TableName":"ENDORSEMENT","Name":"FK_ENDORSEMENT_id_original_contract","Keys":"[id_original_contract]","Target":"CONTRACT","TargetKeys":"[id_contract]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract]=c.[id_original_contract]","NotNull":"c.[id_original_contract] IS NOT NULL","ParentFirst":"id_contract"},
{"TableName":"ENDORSEMENT","Name":"FK_ENDORSEMENT_updated_by_USER","Keys":"[updated_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[updated_by]","NotNull":"c.[updated_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"INVOICE","Name":"FK_INVOICE_CLAIM","Keys":"[Claim_ref]","Target":"CLAIM","TargetKeys":"[claim_ref]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[claim_ref]=c.[Claim_ref]","NotNull":"c.[Claim_ref] IS NOT NULL","ParentFirst":"claim_ref"},
{"TableName":"INVOICE","Name":"FK_INVOICE_created_by_USER","Keys":"[created_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[created_by]","NotNull":"c.[created_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"INVOICE","Name":"FK_INVOICE_id_contract","Keys":"[id_contract]","Target":"CONTRACT","TargetKeys":"[id_contract]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract]=c.[id_contract]","NotNull":"c.[id_contract] IS NOT NULL","ParentFirst":"id_contract"},
{"TableName":"INVOICE","Name":"FK_INVOICE_id_counterparty","Keys":"[Id_counterparty]","Target":"Counterparties","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[Id_counterparty]","NotNull":"c.[Id_counterparty] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"INVOICE","Name":"FK_INVOICE_id_currency","Keys":"[Id_currency]","Target":"CURRENCY","TargetKeys":"[id_currency]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_currency]=c.[Id_currency]","NotNull":"c.[Id_currency] IS NOT NULL","ParentFirst":"id_currency"},
{"TableName":"INVOICE","Name":"FK_INVOICE_id_disbursement","Keys":"[Id_disbursement]","Target":"DISBURSEMENT","TargetKeys":"[id_disbursement]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_disbursement]=c.[Id_disbursement]","NotNull":"c.[Id_disbursement] IS NOT NULL","ParentFirst":"id_disbursement"},
{"TableName":"INVOICE","Name":"FK_INVOICE_id_endorsement","Keys":"[id_endorsement]","Target":"ENDORSEMENT","TargetKeys":"[id_endorsement]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_endorsement]=c.[id_endorsement]","NotNull":"c.[id_endorsement] IS NOT NULL","ParentFirst":"id_endorsement"},
{"TableName":"INVOICE","Name":"FK_INVOICE_id_panel","Keys":"[Id_panel]","Target":"CONTRACT_PANEL","TargetKeys":"[id_panel]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_panel]=c.[Id_panel]","NotNull":"c.[Id_panel] IS NOT NULL","ParentFirst":"id_panel"},
{"TableName":"INVOICE","Name":"FK_INVOICE_id_receipt_allocation","Keys":"[Id_receipt_allocation]","Target":"RECEIPT_ALLOCATION","TargetKeys":"[id_receipt_allocation]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_receipt_allocation]=c.[Id_receipt_allocation]","NotNull":"c.[Id_receipt_allocation] IS NOT NULL","ParentFirst":"id_receipt_allocation"},
{"TableName":"INVOICE","Name":"FK_INVOICE_id_user_USER","Keys":"[id_user]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[id_user]","NotNull":"c.[id_user] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"INVOICE","Name":"FK_INVOICE_remittance_ref","Keys":"[Remittance_ref]","Target":"REMITTANCE_REF","TargetKeys":"[remittance_ref]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[remittance_ref]=c.[Remittance_ref]","NotNull":"c.[Remittance_ref] IS NOT NULL","ParentFirst":"remittance_ref"},
{"TableName":"INVOICE","Name":"FK_INVOICE_updated_by_USER","Keys":"[updated_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[updated_by]","NotNull":"c.[updated_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"INVOICE_CREDIT_APPLICATION","Name":"FK_INVOICE_CREDIT_APPLICATION_avoir_invoice","Keys":"[avoir_invoice_id]","Target":"INVOICE","TargetKeys":"[id_invoice]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_invoice]=c.[avoir_invoice_id]","NotNull":"c.[avoir_invoice_id] IS NOT NULL","ParentFirst":"id_invoice"},
{"TableName":"INVOICE_CREDIT_APPLICATION","Name":"FK_INVOICE_CREDIT_APPLICATION_bank_receipt","Keys":"[id_bank_receipt]","Target":"BANK_RECEIPT","TargetKeys":"[id_bank_receipt]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_bank_receipt]=c.[id_bank_receipt]","NotNull":"c.[id_bank_receipt] IS NOT NULL","ParentFirst":"id_bank_receipt"},
{"TableName":"INVOICE_CREDIT_APPLICATION","Name":"FK_INVOICE_CREDIT_APPLICATION_operation","Keys":"[operation_id]","Target":"INVOICE_PAIRING_OPERATION","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[operation_id]","NotNull":"c.[operation_id] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"INVOICE_CREDIT_APPLICATION","Name":"FK_INVOICE_CREDIT_APPLICATION_target_invoice","Keys":"[target_invoice_id]","Target":"INVOICE","TargetKeys":"[id_invoice]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_invoice]=c.[target_invoice_id]","NotNull":"c.[target_invoice_id] IS NOT NULL","ParentFirst":"id_invoice"},
{"TableName":"INVOICE_PAIRING_OPERATION","Name":"FK_INVOICE_PAIRING_OPERATION_AspNetUsers_CreatedBy","Keys":"[CreatedBy]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[CreatedBy]","NotNull":"c.[CreatedBy] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"INVOICE_PAIRING_OPERATION","Name":"FK_INVOICE_PAIRING_OPERATION_BANK_RECEIPT_ReceiptId","Keys":"[ReceiptId]","Target":"BANK_RECEIPT","TargetKeys":"[id_bank_receipt]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_bank_receipt]=c.[ReceiptId]","NotNull":"c.[ReceiptId] IS NOT NULL","ParentFirst":"id_bank_receipt"},
{"TableName":"INVOICE_PAIRING_OPERATION_LINE","Name":"FK_INVOICE_PAIRING_OPERATION_LINE_INVOICE_PAIRING_OPERATION_OperationId","Keys":"[OperationId]","Target":"INVOICE_PAIRING_OPERATION","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[OperationId]","NotNull":"c.[OperationId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"INVOICE_PAIRING_OPERATION_LINE","Name":"FK_INVOICE_PAIRING_OPERATION_LINE_RECEIPT_ALLOCATION_ReceiptAllocationId","Keys":"[ReceiptAllocationId]","Target":"RECEIPT_ALLOCATION","TargetKeys":"[id_receipt_allocation]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_receipt_allocation]=c.[ReceiptAllocationId]","NotNull":"c.[ReceiptAllocationId] IS NOT NULL","ParentFirst":"id_receipt_allocation"},
{"TableName":"INVOICE_PANEL_ALLOCATION","Name":"FK_INVOICE_PANEL_ALLOCATION_CONTRACT_PANEL_id_panel","Keys":"[id_panel]","Target":"CONTRACT_PANEL","TargetKeys":"[id_panel]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_panel]=c.[id_panel]","NotNull":"c.[id_panel] IS NOT NULL","ParentFirst":"id_panel"},
{"TableName":"INVOICE_PANEL_ALLOCATION","Name":"FK_INVOICE_PANEL_ALLOCATION_Counterparties_id_counterparty","Keys":"[id_counterparty]","Target":"Counterparties","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[id_counterparty]","NotNull":"c.[id_counterparty] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"INVOICE_PANEL_ALLOCATION","Name":"FK_INVOICE_PANEL_ALLOCATION_INVOICE_id_invoice","Keys":"[id_invoice]","Target":"INVOICE","TargetKeys":"[id_invoice]","DeleteAction":"CASCADE","UpdateAction":"NO_ACTION","Predicate":"p.[id_invoice]=c.[id_invoice]","NotNull":"c.[id_invoice] IS NOT NULL","ParentFirst":"id_invoice"},
{"TableName":"IRIS_BANK_ACCOUNT","Name":"FK_IRIS_BANK_ACCOUNT_CURRENCY","Keys":"[id_currency]","Target":"CURRENCY","TargetKeys":"[id_currency]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_currency]=c.[id_currency]","NotNull":"c.[id_currency] IS NOT NULL","ParentFirst":"id_currency"},
{"TableName":"NOTIFICATION","Name":"FK_NOTIFICATION_OUTGOING_CLOSING_closing_id","Keys":"[closing_id]","Target":"OUTGOING_CLOSING","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[closing_id]","NotNull":"c.[closing_id] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"OUTGOING_CLOSING","Name":"FK_OUTGOING_CLOSING_AspNetUsers_CreatedBy","Keys":"[CreatedBy]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[CreatedBy]","NotNull":"c.[CreatedBy] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"OUTGOING_CLOSING","Name":"FK_OUTGOING_CLOSING_Counterparties_IdCounterparty","Keys":"[IdCounterparty]","Target":"Counterparties","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[IdCounterparty]","NotNull":"c.[IdCounterparty] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"OUTGOING_CLOSING","Name":"FK_OUTGOING_CLOSING_CURRENCY_IdCurrency","Keys":"[IdCurrency]","Target":"CURRENCY","TargetKeys":"[id_currency]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_currency]=c.[IdCurrency]","NotNull":"c.[IdCurrency] IS NOT NULL","ParentFirst":"id_currency"},
{"TableName":"OUTGOING_CLOSING","Name":"FK_OUTGOING_CLOSING_DISBURSEMENT_IdDisbursement","Keys":"[IdDisbursement]","Target":"DISBURSEMENT","TargetKeys":"[id_disbursement]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_disbursement]=c.[IdDisbursement]","NotNull":"c.[IdDisbursement] IS NOT NULL","ParentFirst":"id_disbursement"},
{"TableName":"OUTGOING_CLOSING_LINE","Name":"FK_OUTGOING_CLOSING_LINE_OUTGOING_CLOSING_ClosingId","Keys":"[ClosingId]","Target":"OUTGOING_CLOSING","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[ClosingId]","NotNull":"c.[ClosingId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"OUTGOING_CLOSING_LINE","Name":"FK_OUTGOING_CLOSING_LINE_REMITTANCE_REF_RemittanceId","Keys":"[RemittanceId]","Target":"REMITTANCE_REF","TargetKeys":"[remittance_ref]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[remittance_ref]=c.[RemittanceId]","NotNull":"c.[RemittanceId] IS NOT NULL","ParentFirst":"remittance_ref"},
{"TableName":"PREMIUM_REF","Name":"FK_PREMIUM_REF_created_by_USER","Keys":"[created_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[created_by]","NotNull":"c.[created_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"PREMIUM_REF","Name":"FK_PREMIUM_REF_id_contract","Keys":"[id_contract]","Target":"CONTRACT","TargetKeys":"[id_contract]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract]=c.[id_contract]","NotNull":"c.[id_contract] IS NOT NULL","ParentFirst":"id_contract"},
{"TableName":"PREMIUM_REF","Name":"FK_PREMIUM_REF_id_counterparty","Keys":"[id_counterparty]","Target":"Counterparties","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[id_counterparty]","NotNull":"c.[id_counterparty] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"PREMIUM_REF","Name":"FK_PREMIUM_REF_id_currency","Keys":"[id_currency]","Target":"CURRENCY","TargetKeys":"[id_currency]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_currency]=c.[id_currency]","NotNull":"c.[id_currency] IS NOT NULL","ParentFirst":"id_currency"},
{"TableName":"PREMIUM_REF","Name":"FK_PREMIUM_REF_id_user_USER","Keys":"[id_user]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[id_user]","NotNull":"c.[id_user] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"PREMIUM_REF","Name":"FK_PREMIUM_REF_updated_by_USER","Keys":"[updated_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[updated_by]","NotNull":"c.[updated_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"PROP_DEFICIT","Name":"FK_PROP_DEFICIT_CONTRACT_TREATY_PROP_PropId","Keys":"[PropId]","Target":"CONTRACT_TREATY_PROP","TargetKeys":"[id_contract_treaty_prop]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract_treaty_prop]=c.[PropId]","NotNull":"c.[PropId] IS NOT NULL","ParentFirst":"id_contract_treaty_prop"},
{"TableName":"PROP_DEFICIT","Name":"FK_PROP_DEFICIT_PROP_STATEMENT_OriginStatementId","Keys":"[OriginStatementId]","Target":"PROP_STATEMENT","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[OriginStatementId]","NotNull":"c.[OriginStatementId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"PROP_DEFICIT_USE","Name":"FK_PROP_DEFICIT_USE_PROP_DEFICIT_DeficitId","Keys":"[DeficitId]","Target":"PROP_DEFICIT","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[DeficitId]","NotNull":"c.[DeficitId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"PROP_DEFICIT_USE","Name":"FK_PROP_DEFICIT_USE_PROP_STATEMENT_StatementId","Keys":"[StatementId]","Target":"PROP_STATEMENT","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[StatementId]","NotNull":"c.[StatementId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"PROP_FREQUENCY","Name":"FK_PROP_FREQUENCY_CONTRACT_TREATY_PROP_PropId","Keys":"[PropId]","Target":"CONTRACT_TREATY_PROP","TargetKeys":"[id_contract_treaty_prop]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract_treaty_prop]=c.[PropId]","NotNull":"c.[PropId] IS NOT NULL","ParentFirst":"id_contract_treaty_prop"},
{"TableName":"PROP_RESERVE_CONFIG","Name":"FK_PROP_RESERVE_CONFIG_CONTRACT_TREATY_PROP_PropId","Keys":"[PropId]","Target":"CONTRACT_TREATY_PROP","TargetKeys":"[id_contract_treaty_prop]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract_treaty_prop]=c.[PropId]","NotNull":"c.[PropId] IS NOT NULL","ParentFirst":"id_contract_treaty_prop"},
{"TableName":"PROP_RESERVE_RELEASE","Name":"FK_PROP_RESERVE_RELEASE_PROP_RETAINED_RESERVE_RetentionId","Keys":"[RetentionId]","Target":"PROP_RETAINED_RESERVE","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[RetentionId]","NotNull":"c.[RetentionId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"PROP_RESERVE_RELEASE","Name":"FK_PROP_RESERVE_RELEASE_PROP_STATEMENT_StatementId","Keys":"[StatementId]","Target":"PROP_STATEMENT","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[StatementId]","NotNull":"c.[StatementId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"PROP_RETAINED_RESERVE","Name":"FK_PROP_RETAINED_RESERVE_PROP_STATEMENT_StatementId","Keys":"[StatementId]","Target":"PROP_STATEMENT","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[StatementId]","NotNull":"c.[StatementId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"PROP_STATEMENT","Name":"FK_PROP_STATEMENT_CONTRACT_TREATY_PROP_PropId","Keys":"[PropId]","Target":"CONTRACT_TREATY_PROP","TargetKeys":"[id_contract_treaty_prop]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract_treaty_prop]=c.[PropId]","NotNull":"c.[PropId] IS NOT NULL","ParentFirst":"id_contract_treaty_prop"},
{"TableName":"PROP_STATEMENT_ENTRY","Name":"FK_PROP_STATEMENT_ENTRY_PROP_STATEMENT_StatementId","Keys":"[StatementId]","Target":"PROP_STATEMENT","TargetKeys":"[Id]","DeleteAction":"CASCADE","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[StatementId]","NotNull":"c.[StatementId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"RECEIPT_ALLOCATION","Name":"FK_RECEIPT_ALLOCATION_claim_ref","Keys":"[claim_ref]","Target":"CLAIM","TargetKeys":"[claim_ref]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[claim_ref]=c.[claim_ref]","NotNull":"c.[claim_ref] IS NOT NULL","ParentFirst":"claim_ref"},
{"TableName":"RECEIPT_ALLOCATION","Name":"FK_RECEIPT_ALLOCATION_id_bank_receipt","Keys":"[id_bank_receipt]","Target":"BANK_RECEIPT","TargetKeys":"[id_bank_receipt]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_bank_receipt]=c.[id_bank_receipt]","NotNull":"c.[id_bank_receipt] IS NOT NULL","ParentFirst":"id_bank_receipt"},
{"TableName":"RECEIPT_ALLOCATION","Name":"FK_RECEIPT_ALLOCATION_id_contract","Keys":"[Id_contract]","Target":"CONTRACT","TargetKeys":"[id_contract]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract]=c.[Id_contract]","NotNull":"c.[Id_contract] IS NOT NULL","ParentFirst":"id_contract"},
{"TableName":"RECEIPT_ALLOCATION","Name":"FK_RECEIPT_ALLOCATION_id_currency","Keys":"[id_currency]","Target":"CURRENCY","TargetKeys":"[id_currency]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_currency]=c.[id_currency]","NotNull":"c.[id_currency] IS NOT NULL","ParentFirst":"id_currency"},
{"TableName":"RECEIPT_ALLOCATION","Name":"FK_RECEIPT_ALLOCATION_id_invoice","Keys":"[id_invoice]","Target":"INVOICE","TargetKeys":"[id_invoice]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_invoice]=c.[id_invoice]","NotNull":"c.[id_invoice] IS NOT NULL","ParentFirst":"id_invoice"},
{"TableName":"RECEIPT_ALLOCATION","Name":"FK_RECEIPT_ALLOCATION_id_panel","Keys":"[Id_panel]","Target":"CONTRACT_PANEL","TargetKeys":"[id_panel]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_panel]=c.[Id_panel]","NotNull":"c.[Id_panel] IS NOT NULL","ParentFirst":"id_panel"},
{"TableName":"RECEIPT_ALLOCATION","Name":"FK_RECEIPT_ALLOCATION_id_user_USER","Keys":"[id_user]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[id_user]","NotNull":"c.[id_user] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"RECEIPT_ALLOCATION","Name":"FK_RECEIPT_ALLOCATION_premium_ref","Keys":"[premium_ref]","Target":"PREMIUM_REF","TargetKeys":"[premium_ref]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[premium_ref]=c.[premium_ref]","NotNull":"c.[premium_ref] IS NOT NULL","ParentFirst":"premium_ref"},
{"TableName":"REMITTANCE_REF","Name":"FK_REMITTANCE_REF_claim_ref","Keys":"[claim_ref]","Target":"CLAIM","TargetKeys":"[claim_ref]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[claim_ref]=c.[claim_ref]","NotNull":"c.[claim_ref] IS NOT NULL","ParentFirst":"claim_ref"},
{"TableName":"REMITTANCE_REF","Name":"FK_REMITTANCE_REF_COLLECTION_NOTE","Keys":"[Id_collection_note]","Target":"COLLECTION_NOTE","TargetKeys":"[id_collection_note]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_collection_note]=c.[Id_collection_note]","NotNull":"c.[Id_collection_note] IS NOT NULL","ParentFirst":"id_collection_note"},
{"TableName":"REMITTANCE_REF","Name":"FK_REMITTANCE_REF_created_by_USER","Keys":"[created_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[created_by]","NotNull":"c.[created_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"REMITTANCE_REF","Name":"FK_REMITTANCE_REF_id_counterparty","Keys":"[id_counterparty]","Target":"Counterparties","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[id_counterparty]","NotNull":"c.[id_counterparty] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"REMITTANCE_REF","Name":"FK_REMITTANCE_REF_id_currency","Keys":"[id_currency]","Target":"CURRENCY","TargetKeys":"[id_currency]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_currency]=c.[id_currency]","NotNull":"c.[id_currency] IS NOT NULL","ParentFirst":"id_currency"},
{"TableName":"REMITTANCE_REF","Name":"FK_REMITTANCE_REF_id_disbursement","Keys":"[id_disbursement]","Target":"DISBURSEMENT","TargetKeys":"[id_disbursement]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_disbursement]=c.[id_disbursement]","NotNull":"c.[id_disbursement] IS NOT NULL","ParentFirst":"id_disbursement"},
{"TableName":"REMITTANCE_REF","Name":"FK_REMITTANCE_REF_id_panel","Keys":"[id_panel]","Target":"CONTRACT_PANEL","TargetKeys":"[id_panel]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_panel]=c.[id_panel]","NotNull":"c.[id_panel] IS NOT NULL","ParentFirst":"id_panel"},
{"TableName":"REMITTANCE_REF","Name":"FK_REMITTANCE_REF_id_receipt_allocation","Keys":"[Id_receipt_allocation]","Target":"RECEIPT_ALLOCATION","TargetKeys":"[id_receipt_allocation]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_receipt_allocation]=c.[Id_receipt_allocation]","NotNull":"c.[Id_receipt_allocation] IS NOT NULL","ParentFirst":"id_receipt_allocation"},
{"TableName":"REMITTANCE_REF","Name":"FK_REMITTANCE_REF_INVOICE_PANEL_ALLOCATION_id_invoice_allocation","Keys":"[id_invoice_allocation]","Target":"INVOICE_PANEL_ALLOCATION","TargetKeys":"[id_invoice_allocation]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_invoice_allocation]=c.[id_invoice_allocation]","NotNull":"c.[id_invoice_allocation] IS NOT NULL","ParentFirst":"id_invoice_allocation"},
{"TableName":"REMITTANCE_REF","Name":"FK_REMITTANCE_REF_premium_ref","Keys":"[premium_ref]","Target":"PREMIUM_REF","TargetKeys":"[premium_ref]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[premium_ref]=c.[premium_ref]","NotNull":"c.[premium_ref] IS NOT NULL","ParentFirst":"premium_ref"},
{"TableName":"REMITTANCE_REF","Name":"FK_REMITTANCE_REF_PROP_STATEMENT_ProportionalStatementId","Keys":"[ProportionalStatementId]","Target":"PROP_STATEMENT","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[ProportionalStatementId]","NotNull":"c.[ProportionalStatementId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"REMITTANCE_REF","Name":"FK_REMITTANCE_REF_source_invoice","Keys":"[source_invoice_id]","Target":"INVOICE","TargetKeys":"[id_invoice]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_invoice]=c.[source_invoice_id]","NotNull":"c.[source_invoice_id] IS NOT NULL","ParentFirst":"id_invoice"},
{"TableName":"REMITTANCE_REF","Name":"FK_REMITTANCE_REF_updated_by_USER","Keys":"[updated_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[updated_by]","NotNull":"c.[updated_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"SLIP_TEMPLATE","Name":"FK_SLIP_TEMPLATE_coverage_item","Keys":"[id_coverage_item]","Target":"COVERAGE_ITEM","TargetKeys":"[id_coverage_item]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_coverage_item]=c.[id_coverage_item]","NotNull":"c.[id_coverage_item] IS NOT NULL","ParentFirst":"id_coverage_item"},
{"TableName":"SLIP_TEMPLATE","Name":"FK_SLIP_TEMPLATE_uploaded_by_USER","Keys":"[uploaded_by]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[uploaded_by]","NotNull":"c.[uploaded_by] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"UserLoginAudits","Name":"FK_UserLoginAudits_AspNetUsers_ActorUserId","Keys":"[ActorUserId]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[ActorUserId]","NotNull":"c.[ActorUserId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"UserLoginAudits","Name":"FK_UserLoginAudits_AspNetUsers_UserId","Keys":"[UserId]","Target":"AspNetUsers","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[UserId]","NotNull":"c.[UserId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"UserLoginAudits","Name":"FK_UserLoginAudits_AUTH_SESSION_SessionId","Keys":"[SessionId]","Target":"AUTH_SESSION","TargetKeys":"[Id]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[Id]=c.[SessionId]","NotNull":"c.[SessionId] IS NOT NULL","ParentFirst":"Id"},
{"TableName":"XOL_INSTALLMENT","Name":"FK_XOL_INSTALLMENT_LAYER","Keys":"[LayerId]","Target":"CONTRACT_TREATY_NONPROP","TargetKeys":"[id_contract_nonprop]","DeleteAction":"CASCADE","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract_nonprop]=c.[LayerId]","NotNull":"c.[LayerId] IS NOT NULL","ParentFirst":"id_contract_nonprop"},
{"TableName":"XOL_LAYER_ACTIVATION","Name":"FK_XOL_ACTIVATION_CONTRACT","Keys":"[IdContract]","Target":"CONTRACT_XOL_TERMS","TargetKeys":"[IdContract]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[IdContract]=c.[IdContract]","NotNull":"c.[IdContract] IS NOT NULL","ParentFirst":"IdContract"},
{"TableName":"XOL_LAYER_ACTIVATION","Name":"FK_XOL_ACTIVATION_LAYER","Keys":"[LayerId]","Target":"CONTRACT_TREATY_NONPROP","TargetKeys":"[id_contract_nonprop]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract_nonprop]=c.[LayerId]","NotNull":"c.[LayerId] IS NOT NULL","ParentFirst":"id_contract_nonprop"},
{"TableName":"XOL_LAYER_ACTIVATION","Name":"FK_XOL_ACTIVATION_PREVIOUS","Keys":"[PreviousLayerId]","Target":"CONTRACT_TREATY_NONPROP","TargetKeys":"[id_contract_nonprop]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract_nonprop]=c.[PreviousLayerId]","NotNull":"c.[PreviousLayerId] IS NOT NULL","ParentFirst":"id_contract_nonprop"},
{"TableName":"XOL_LAYER_ADJUSTMENT","Name":"FK_XOL_ADJUSTMENT_LAYER","Keys":"[LayerId]","Target":"CONTRACT_TREATY_NONPROP","TargetKeys":"[id_contract_nonprop]","DeleteAction":"NO_ACTION","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract_nonprop]=c.[LayerId]","NotNull":"c.[LayerId] IS NOT NULL","ParentFirst":"id_contract_nonprop"},
{"TableName":"XOL_REINSTATEMENT","Name":"FK_XOL_REINSTATEMENT_LAYER","Keys":"[LayerId]","Target":"CONTRACT_TREATY_NONPROP","TargetKeys":"[id_contract_nonprop]","DeleteAction":"CASCADE","UpdateAction":"NO_ACTION","Predicate":"p.[id_contract_nonprop]=c.[LayerId]","NotNull":"c.[LayerId] IS NOT NULL","ParentFirst":"id_contract_nonprop"}
]') WITH (TableName sysname,Name sysname,Keys nvarchar(max),Target sysname,TargetKeys nvarchar(max),DeleteAction nvarchar(30),UpdateAction nvarchar(30),Predicate nvarchar(max),NotNull nvarchar(max),ParentFirst sysname);
INSERT #Checks
SELECT * FROM OPENJSON(N'[
{"TableName":"AUTH_SESSION","Name":"CK_AUTH_SESSION_Status","Definition":"([Status]=''Revoked'' OR [Status]=''Expired'' OR [Status]=''LoggedOut'' OR [Status]=''Active'')"},
{"TableName":"AUTH_SESSION","Name":"CK_AUTH_SESSION_Times","Definition":"([ExpiresAtUtc]>=[LoginAtUtc] AND [LastActivityAtUtc]>=[LoginAtUtc])"},
{"TableName":"AVOIR_REFUND_SETTLEMENT","Name":"CK_AVOIR_REFUND_SETTLEMENT_amount_positive","Definition":"([amount]>(0))"},
{"TableName":"CONTRACT","Name":"CK_CONTRACT_dates","Definition":"([expiry_date]>=[inception_date])"},
{"TableName":"CONTRACT_PANEL","Name":"CK_CONTRACT_PANEL_signed_pct","Definition":"([signed_share_pct] IS NULL OR [signed_share_pct]>=(0) AND [signed_share_pct]<=(100))"},
{"TableName":"CONTRACT_PANEL","Name":"CK_CONTRACT_PANEL_written_pct","Definition":"([written_share_pct] IS NULL OR [written_share_pct]>=(0) AND [written_share_pct]<=(100))"},
{"TableName":"CONTRACT_XOL_TERMS","Name":"CK_XOL_share_basis","Definition":"([ParticipationShareBasis] IS NULL OR ([ParticipationShareBasis]=''Signed'' OR [ParticipationShareBasis]=''Written''))"},
{"TableName":"INVOICE_CREDIT_APPLICATION","Name":"CK_INVOICE_CREDIT_APPLICATION_amount_positive","Definition":"([amount]>(0))"},
{"TableName":"RECEIPT_ALLOCATION","Name":"CK_RECEIPT_ALLOCATION_target","Definition":"([Target_type]=N''PREMIUM'' AND ([premium_ref] IS NOT NULL AND [Id_contract] IS NULL OR [premium_ref] IS NULL AND [Id_contract] IS NOT NULL) AND [claim_ref] IS NULL AND [id_invoice] IS NULL OR [Target_type]=N''CLAIM'' AND [claim_ref] IS NOT NULL AND [premium_ref] IS NULL AND [Id_contract] IS NULL AND [id_invoice] IS NULL OR [Target_type]=N''INVOICE'' AND [id_invoice] IS NOT NULL AND [premium_ref] IS NULL AND [claim_ref] IS NULL AND [Id_contract] IS NULL)"},
{"TableName":"XOL_INSTALLMENT","Name":"CK_XOL_INSTALLMENT_amount","Definition":"([Amount] IS NULL OR [Amount]>=(0))"},
{"TableName":"XOL_INSTALLMENT","Name":"CK_XOL_INSTALLMENT_sequence","Definition":"([Sequence]>(0))"},
{"TableName":"XOL_INSTALLMENT","Name":"CK_XOL_REMINDER_INTERVAL","Definition":"([ReminderIntervalDays]>=(1) AND [ReminderIntervalDays]<=(365))"},
{"TableName":"XOL_LAYER_ADJUSTMENT","Name":"CK_XOL_ADJUSTMENT_AMOUNTS","Definition":"(([Epi] IS NULL OR [Epi]>=(0)) AND [AchievedPremium]>=(0) AND [Mdp]>=(0) AND [GrossAdjustedPremium]>=(0) AND [AdditionalPremium]>=(0))"},
{"TableName":"XOL_LAYER_ADJUSTMENT","Name":"CK_XOL_ADJUSTMENT_PRECISION","Definition":"([CurrencyDecimalPlaces]>=(0) AND [CurrencyDecimalPlaces]<=(4))"},
{"TableName":"XOL_LAYER_ADJUSTMENT","Name":"CK_XOL_ADJUSTMENT_RATE","Definition":"([AdjustableRatePct]>=(0) AND [AdjustableRatePct]<=(100))"},
{"TableName":"XOL_REINSTATEMENT","Name":"CK_XOL_REINSTATEMENT_condition","Definition":"([Condition]=''Free'' OR [Condition]=''ProRataCapacity'' OR [Condition]=''ProRataCapacityAndPeriod'')"},
{"TableName":"XOL_REINSTATEMENT","Name":"CK_XOL_REINSTATEMENT_sequence","Definition":"([Sequence]>(0))"}
]') WITH (TableName sysname,Name sysname,Definition nvarchar(max));

CREATE TABLE #Plan(TableName sysname COLLATE DATABASE_DEFAULT,ColumnName sysname COLLATE DATABASE_DEFAULT NULL,Action nvarchar(30),Reason nvarchar(400));
CREATE TABLE #Actions(Step int IDENTITY,Operation nvarchar(40),ObjectName nvarchar(400));
CREATE TABLE #BeforeRows(TableName sysname COLLATE DATABASE_DEFAULT PRIMARY KEY,RowsBefore bigint,IdentityBefore decimal(38,0));
CREATE TABLE #BeforeMoney(TableName sysname COLLATE DATABASE_DEFAULT,ColumnName sysname COLLATE DATABASE_DEFAULT,TotalBefore decimal(38,8),PRIMARY KEY(TableName,ColumnName));
CREATE TABLE #DataReview(ReviewCode nvarchar(100),RowsRequiringReview bigint);
DECLARE @ReviewSql nvarchar(max)=N'
 IF COL_LENGTH(N''dbo.COLLECTION_NOTE'',N''Claim_ref'') IS NOT NULL AND COL_LENGTH(N''dbo.COLLECTION_NOTE'',N''Id_claim'') IS NOT NULL
 INSERT #DataReview SELECT N''COLLECTION_NOTE_CANONICAL_CLAIM_LINK'',COUNT_BIG(*) FROM dbo.COLLECTION_NOTE WHERE Claim_ref IS NOT NULL AND Claim_ref<>Id_claim;
 IF COL_LENGTH(N''dbo.OUTGOING_CLOSING_LINE'',N''PayableAmount'') IS NOT NULL AND COL_LENGTH(N''dbo.OUTGOING_CLOSING'',N''IdDisbursement'') IS NOT NULL
 INSERT #DataReview SELECT N''LEGACY_OPEN_CLOSING_SIGN_REVIEW'',COUNT_BIG(*) FROM dbo.OUTGOING_CLOSING_LINE l JOIN dbo.OUTGOING_CLOSING c ON c.Id=l.ClosingId JOIN dbo.REMITTANCE_REF r ON r.Remittance_ref=l.RemittanceId JOIN dbo.CURRENCY u ON u.id_currency=c.IdCurrency
 WHERE c.IsActive=1 AND l.IsActive=1 AND c.IdDisbursement IS NULL AND c.Status IN(N''Draft'',N''AwaitingFinanceDisbursement'') AND UPPER(LTRIM(RTRIM(r.Source_type))) IN(N''PREMIUM'',N''AVOIR'') AND l.PayableAmount<>
 ROUND(ABS(COALESCE(r.Net_payable_amount,0)),CASE WHEN u.Decimal_places IS NULL THEN 2 WHEN u.Decimal_places<0 THEN 0 WHEN u.Decimal_places>4 THEN 4 ELSE u.Decimal_places END)*CASE WHEN UPPER(LTRIM(RTRIM(r.Source_type)))=N''AVOIR'' THEN -1 ELSE 1 END;
 IF COL_LENGTH(N''dbo.INVOICE_PANEL_ALLOCATION'',N''brokerage_pct'') IS NOT NULL AND COL_LENGTH(N''dbo.INVOICE'',N''Id_currency'') IS NOT NULL
 INSERT #DataReview SELECT N''LEGACY_BROKERAGE_SNAPSHOT_REVIEW'',COUNT_BIG(*) FROM dbo.INVOICE_PANEL_ALLOCATION a JOIN dbo.INVOICE i ON i.Id_invoice=a.id_invoice JOIN dbo.CURRENCY u ON u.id_currency=i.Id_currency
 WHERE a.brokerage_amount<>ROUND(a.gross_premium*COALESCE(a.brokerage_pct,0)/100.0,CASE WHEN u.Decimal_places IS NULL THEN 2 WHEN u.Decimal_places<0 THEN 0 WHEN u.Decimal_places>4 THEN 4 ELSE u.Decimal_places END)
 AND a.brokerage_amount=ROUND(a.net_amount*COALESCE(a.brokerage_pct,0)/100.0,CASE WHEN u.Decimal_places IS NULL THEN 2 WHEN u.Decimal_places<0 THEN 0 WHEN u.Decimal_places>4 THEN 4 ELSE u.Decimal_places END);';

DECLARE @ColumnPlanSql nvarchar(max)=N'INSERT #Plan
SELECT e.TableName,NULL,N''BLOCK'',N''Required exported/core table is missing; this is not a database bootstrap.''
FROM #Tables e WHERE e.AllowCreate=0 AND OBJECT_ID(N''dbo.''+QUOTENAME(e.TableName),N''U'') IS NULL;
INSERT #Plan
SELECT e.TableName,NULL,N''CREATE TABLE'',N''New application extension table; keys/relationships validated independently.''
FROM #Tables e WHERE e.AllowCreate=1 AND OBJECT_ID(N''dbo.''+QUOTENAME(e.TableName),N''U'') IS NULL;
INSERT #Plan
SELECT e.TableName,e.ColumnName,
 CASE WHEN c.column_id IS NULL THEN CASE WHEN e.IdentityFlag=1 AND OBJECT_ID(N''dbo.''+QUOTENAME(e.TableName),N''U'') IS NOT NULL THEN N''BLOCK'' ELSE N''ADD COLUMN'' END
 WHEN c.is_computed=1 OR c.is_identity<>e.IdentityFlag OR ty.is_user_defined=1 THEN N''BLOCK''
 WHEN (ty.name=e.TypeName AND
       (e.TypeName NOT IN(N''nvarchar'',N''varchar'',N''nchar'',N''char'',N''varbinary'',N''binary'') OR c.max_length=e.MaxLength OR (e.MaxLength<>-1 AND (c.max_length=-1 OR c.max_length>e.MaxLength))) AND
       (e.TypeName NOT IN(N''decimal'',N''numeric'',N''datetime2'',N''datetimeoffset'',N''time'') OR (c.precision=e.Precision AND c.scale=e.Scale)) AND
       (c.is_nullable=e.Nullable OR (e.TableName=N''CONTRACT_PANEL'' AND e.ColumnName=N''status'')))
      OR (e.TableName=N''SLIP_TEMPLATE'' AND e.ColumnName=N''sha256_hash'' AND ty.name IN(N''char'',N''nchar'') AND c.max_length=CASE WHEN ty.name=N''char'' THEN 64 ELSE 128 END AND c.is_nullable=e.Nullable)
 THEN N''KEEP''
 WHEN e.Allowed=N''WIDEN_BANK'' AND ty.name=N''nvarchar'' AND c.is_nullable=e.Nullable THEN N''WIDEN''
 WHEN e.Allowed=N''RATE'' AND ty.name IN(N''int'',N''decimal'',N''numeric'') AND c.is_nullable=e.Nullable THEN N''RATE CHECK''
 ELSE N''BLOCK'' END,
 CASE WHEN c.column_id IS NULL THEN N''Missing column: nullable/defaulted additions are supported; populated required columns without reviewed defaults abort.''
 ELSE N''Expected ''+e.TypeSql+CASE WHEN e.Nullable=1 THEN N'' NULL'' ELSE N'' NOT NULL'' END+N''; incompatible existing definitions are not silently repaired.'' END
FROM #Columns e
LEFT JOIN sys.columns c ON c.object_id=OBJECT_ID(N''dbo.''+QUOTENAME(e.TableName),N''U'') AND c.name=e.ColumnName
LEFT JOIN sys.types ty ON ty.user_type_id=c.user_type_id;

';
EXEC sys.sp_executesql @ColumnPlanSql;

RAISERROR(N'IRIS: read-only preflight / planned upgrade',10,1) WITH NOWAIT;
SELECT @@SERVERNAME AS ServerName,DB_NAME() AS DatabaseName,
 CONVERT(nvarchar(128),SERVERPROPERTY('ProductVersion')) AS SqlVersion,
 DATABASEPROPERTYEX(DB_NAME(),'Collation') AS DatabaseCollation,@ApplyUpgrade AS ApplyUpgrade,@XofAction AS CurrencyPolicy;
SELECT TableName,ColumnName,Action,Reason FROM #Plan WHERE Action<>N'KEEP' ORDER BY TableName,ColumnName;
SELECT t.name AS TableName,SUM(p.rows) AS ApproximateRows
FROM sys.tables t JOIN sys.partitions p ON p.object_id=t.object_id AND p.index_id IN(0,1)
WHERE t.is_ms_shipped=0 GROUP BY t.name ORDER BY t.name;
IF OBJECT_ID(N'dbo.CURRENCY',N'U') IS NOT NULL AND NOT EXISTS(SELECT 1 FROM #Columns WHERE TableName=N'CURRENCY' AND COL_LENGTH(N'dbo.CURRENCY',ColumnName) IS NULL)
 EXEC(N'SELECT id_currency,currency_code,currency_symbol,name,decimal_places,is_default,is_active,country FROM dbo.CURRENCY WHERE UPPER(LTRIM(RTRIM(currency_code))) IN (N''XOF'',N''FCFA'',N''FFCA'') ORDER BY id_currency;');
IF @ApplyUpgrade=0
BEGIN
 BEGIN TRY EXEC sys.sp_executesql @ReviewSql; END TRY
 BEGIN CATCH SELECT N'DATA_DIAGNOSTICS_REQUIRE_SCHEMA_REVIEW' AS Result,ERROR_MESSAGE() AS DiagnosticError; END CATCH;
 SELECT ReviewCode,RowsRequiringReview FROM #DataReview;
 -- Structural metadata only: no identities, credentials, documents, or financial row contents are returned.
 -- This result is needed to compare the live hosted schema with the reviewed export/model; history is not authoritative.
 SELECT t.name AS Name,
 JSON_QUERY((SELECT c.name AS Name,ty.name AS Type,c.max_length AS Length,c.precision AS Precision,c.scale AS Scale,c.is_nullable AS Nullable,c.is_identity AS IsIdentity,c.is_computed AS IsComputed,c.collation_name AS Collation,dc.definition AS DefaultSql,cc.definition AS ComputedSql FROM sys.columns c JOIN sys.types ty ON c.user_type_id=ty.user_type_id LEFT JOIN sys.default_constraints dc ON dc.object_id=c.default_object_id LEFT JOIN sys.computed_columns cc ON cc.object_id=c.object_id AND cc.column_id=c.column_id WHERE c.object_id=t.object_id ORDER BY c.column_id FOR JSON PATH)) AS Columns,
 JSON_QUERY((SELECT i.name AS Name,i.is_primary_key AS IsPrimary,i.is_unique AS IsUnique,i.type AS Type,i.filter_definition AS Filter,i.is_disabled AS IsDisabled,JSON_QUERY((SELECT c.name AS Name,ic.is_descending_key AS Descending,ic.is_included_column AS Included,ic.key_ordinal AS Ordinal FROM sys.index_columns ic JOIN sys.columns c ON c.object_id=ic.object_id AND c.column_id=ic.column_id WHERE ic.object_id=i.object_id AND ic.index_id=i.index_id ORDER BY ic.index_column_id FOR JSON PATH)) AS Columns FROM sys.indexes i WHERE i.object_id=t.object_id AND i.index_id>0 AND i.is_hypothetical=0 ORDER BY i.name FOR JSON PATH)) AS Indexes,
 JSON_QUERY((SELECT f.name AS Name,OBJECT_NAME(f.referenced_object_id) AS Target,f.delete_referential_action_desc AS DeleteAction,f.update_referential_action_desc AS UpdateAction,f.is_disabled AS IsDisabled,f.is_not_trusted AS NotTrusted,JSON_QUERY((SELECT COL_NAME(fc.parent_object_id,fc.parent_column_id) AS Name,COL_NAME(fc.referenced_object_id,fc.referenced_column_id) AS TargetName FROM sys.foreign_key_columns fc WHERE fc.constraint_object_id=f.object_id ORDER BY fc.constraint_column_id FOR JSON PATH)) AS Columns FROM sys.foreign_keys f WHERE f.parent_object_id=t.object_id ORDER BY f.name FOR JSON PATH)) AS ForeignKeys,
 JSON_QUERY((SELECT ck.name AS Name,ck.definition AS Definition,ck.is_disabled AS IsDisabled,ck.is_not_trusted AS NotTrusted FROM sys.check_constraints ck WHERE ck.parent_object_id=t.object_id ORDER BY ck.name FOR JSON PATH)) AS Checks
FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id WHERE s.name='dbo' AND t.is_ms_shipped=0 ORDER BY t.name FOR JSON PATH;

 SELECT N'PREFLIGHT_ONLY_NO_PERSISTED_CHANGES' AS Result;
 RETURN;
END;

-- ================= APPROVED ATOMIC UPGRADE =================
IF EXISTS(SELECT 1 FROM #Plan WHERE Action=N'BLOCK')
 THROW 53005,N'Preflight found missing core tables or incompatible columns. Return preflight output for review.',1;

DECLARE @table sysname,@column sysname,@object sysname,@sql nvarchar(max),@message nvarchar(2048),@typeSql nvarchar(100),
 @nullable bit,@identity bit,@default nvarchar(max),@policy nvarchar(30),@action nvarchar(30),
 @count bigint,@idBefore decimal(38,0),@amount decimal(38,8),@before decimal(38,8),@keys nvarchar(max),@groups nvarchar(max),
 @actualKeys nvarchar(max),@actualIncludes nvarchar(max),@filter nvarchar(max),@actualFilter nvarchar(max),@includes nvarchar(max),
 @unique bit,@indexId int,@target sysname,@targetKeys nvarchar(max),@predicate nvarchar(max),@notNull nvarchar(max),@first sysname,
 @delete nvarchar(30),@update nvarchar(30),@definition nvarchar(max),@actual nvarchar(max),@expectedDefault nvarchar(max),@actualDefault nvarchar(max),
 @legacyCount int,@xofCount int,@currencyDelta int=0,@currencyId int,@lock int;

BEGIN TRY
 BEGIN TRANSACTION;
 EXEC @lock=sys.sp_getapplock @Resource=N'IRIS:Schema:DevelopHosted:20261229',@LockMode=N'Exclusive',@LockOwner=N'Transaction',@LockTimeout=30000;
 IF @lock<0 THROW 53006,N'Another consolidated deployment is active.',1;
 -- An operator must stop application writes first. Hold table locks to preserve the before/after snapshots.
 -- Includes legacy/extra dbo tables; they are not dropped, recreated or emptied.
 RAISERROR(N'IRIS stage 1/7: lock existing tables and preserve row/identity/financial totals',10,1) WITH NOWAIT;
 DECLARE row_snapshot CURSOR LOCAL FAST_FORWARD FOR SELECT name FROM sys.tables WHERE schema_id=SCHEMA_ID(N'dbo') AND is_ms_shipped=0 ORDER BY name;
 OPEN row_snapshot; FETCH NEXT FROM row_snapshot INTO @table;
 WHILE @@FETCH_STATUS=0
 BEGIN
  SET @sql=N'SELECT @n=COUNT_BIG(*) FROM dbo.'+QUOTENAME(@table)+N' WITH(TABLOCKX,HOLDLOCK);';
  EXEC sys.sp_executesql @sql,N'@n bigint OUTPUT',@count OUTPUT;
  INSERT #BeforeRows VALUES(@table,@count,IDENT_CURRENT(N'dbo.'+QUOTENAME(@table)));
  FETCH NEXT FROM row_snapshot INTO @table;
 END;
 CLOSE row_snapshot; DEALLOCATE row_snapshot;
 -- Refresh structural validation after acquiring locks, before any persistent DDL.
 DELETE #Plan; EXEC sys.sp_executesql @ColumnPlanSql;
 IF EXISTS(SELECT 1 FROM #Plan WHERE Action=N'BLOCK') THROW 53005,N'Schema changed or is incompatible after deployment lock acquisition.',1;
 DECLARE money_snapshot CURSOR LOCAL FAST_FORWARD FOR
 SELECT t.name,c.name FROM sys.tables t JOIN sys.columns c ON c.object_id=t.object_id JOIN sys.types ty ON ty.user_type_id=c.user_type_id
 WHERE t.schema_id=SCHEMA_ID(N'dbo') AND t.is_ms_shipped=0 AND c.is_computed=0 AND ty.name IN(N'decimal',N'numeric',N'money',N'smallmoney') AND c.precision-c.scale<=30 ORDER BY t.name,c.column_id;
 OPEN money_snapshot; FETCH NEXT FROM money_snapshot INTO @table,@column;
 WHILE @@FETCH_STATUS=0
 BEGIN
  SET @sql=N'SELECT @a=SUM(CONVERT(decimal(38,8),'+QUOTENAME(@column)+N')) FROM dbo.'+QUOTENAME(@table)+N';';
  EXEC sys.sp_executesql @sql,N'@a decimal(38,8) OUTPUT',@amount OUTPUT;
  INSERT #BeforeMoney VALUES(@table,@column,@amount);
  FETCH NEXT FROM money_snapshot INTO @table,@column;
 END;
 CLOSE money_snapshot; DEALLOCATE money_snapshot;

 -- Require an explicit reviewed currency policy BEFORE any persistent schema operation.
 SELECT @legacyCount=COUNT(*) FROM dbo.CURRENCY WHERE UPPER(LTRIM(RTRIM(currency_code))) IN(N'FCFA',N'FFCA');
 SELECT @xofCount=COUNT(*) FROM dbo.CURRENCY WHERE UPPER(LTRIM(RTRIM(currency_code)))=N'XOF';
 IF @legacyCount>1 OR @xofCount>1 THROW 53007,N'Ambiguous CFA/XOF reference rows; no IDs will be merged or repaired.',1;
 IF @xofCount=0 AND @XofAction=N'REVIEW' THROW 53008,N'XOF is absent. Review hosted currency IDs and explicitly choose ADD_XOF_KEEP_LEGACY or RENAME_REVIEWED_LEGACY.',1;
 IF @xofCount=0 AND @XofAction=N'RENAME_REVIEWED_LEGACY' AND
    NOT EXISTS(SELECT 1 FROM dbo.CURRENCY WHERE id_currency=@ReviewedLegacyCurrencyId AND UPPER(LTRIM(RTRIM(currency_code))) IN(N'FCFA',N'FFCA'))
  THROW 53009,N'Reviewed legacy currency ID does not identify the single FCFA/FFCA row.',1;
 IF @xofCount=1 AND @XofAction=N'RENAME_REVIEWED_LEGACY' AND NOT EXISTS(SELECT 1 FROM dbo.CURRENCY WHERE id_currency=@ReviewedLegacyCurrencyId AND UPPER(LTRIM(RTRIM(currency_code)))=N'XOF')
  THROW 53009,N'Existing XOF ID differs from the explicitly approved legacy rename ID.',1;
 IF @xofCount=1 AND EXISTS(SELECT 1 FROM dbo.CURRENCY WHERE UPPER(LTRIM(RTRIM(currency_code)))=N'XOF' AND (decimal_places IS NULL OR decimal_places<>0))
  THROW 53010,N'Existing XOF precision is incompatible. Review without rewriting financial records.',1;

 RAISERROR(N'IRIS stage 2/7: add extension tables and compatible columns',10,1) WITH NOWAIT;
 DECLARE new_tables CURSOR LOCAL FAST_FORWARD FOR SELECT TableName,CreateSql FROM #Tables WHERE AllowCreate=1 ORDER BY Ordinal;
 OPEN new_tables; FETCH NEXT FROM new_tables INTO @table,@sql;
 WHILE @@FETCH_STATUS=0
 BEGIN
  IF OBJECT_ID(N'dbo.'+QUOTENAME(@table),N'U') IS NULL
  BEGIN EXEC sys.sp_executesql @sql; INSERT #Actions VALUES(N'CREATE TABLE',@table); END;
  FETCH NEXT FROM new_tables INTO @table,@sql;
 END;
 CLOSE new_tables; DEALLOCATE new_tables;
 DECLARE column_work CURSOR LOCAL FAST_FORWARD FOR
 SELECT e.TableName,e.ColumnName,e.TypeSql,e.Nullable,e.IdentityFlag,e.DefaultSql,e.Policy,p.Action
 FROM #Columns e JOIN #Plan p ON p.TableName=e.TableName AND p.ColumnName=e.ColumnName ORDER BY e.TableName,e.ColumnName;
 OPEN column_work; FETCH NEXT FROM column_work INTO @table,@column,@typeSql,@nullable,@identity,@default,@policy,@action;
 WHILE @@FETCH_STATUS=0
 BEGIN
  IF COL_LENGTH(N'dbo.'+QUOTENAME(@table),@column) IS NULL
  BEGIN
   IF @identity=1 THROW 53011,N'Missing identity column cannot be reconstructed on an existing table.',1;
   IF @policy=N'LOGIN_EVENT_TYPE'
   BEGIN
    EXEC(N'ALTER TABLE dbo.UserLoginAudits ADD EventType nvarchar(30) NULL;');
    EXEC(N'UPDATE dbo.UserLoginAudits SET EventType=CASE WHEN Succeeded=1 THEN N''LoginSuccessful'' ELSE N''LoginFailed'' END;');
    EXEC(N'ALTER TABLE dbo.UserLoginAudits ALTER COLUMN EventType nvarchar(30) NOT NULL;');
   END
   ELSE
   BEGIN
    IF @nullable=0 AND @default IS NULL
    BEGIN
     SET @sql=N'IF EXISTS(SELECT 1 FROM dbo.'+QUOTENAME(@table)+N') THROW 53012,N''Cannot invent values for a missing required column on a populated table.'',1;';
     EXEC sys.sp_executesql @sql;
    END;
    SET @sql=N'ALTER TABLE dbo.'+QUOTENAME(@table)+N' ADD '+QUOTENAME(@column)+N' '+@typeSql+CASE WHEN @nullable=1 THEN N' NULL' ELSE N' NOT NULL' END+
      CASE WHEN @default IS NOT NULL THEN N' DEFAULT '+@default+CASE WHEN @nullable=0 THEN N' WITH VALUES' ELSE N'' END ELSE N'' END+N';';
    EXEC sys.sp_executesql @sql;
   END;
   INSERT #Actions VALUES(N'ADD COLUMN',@table+N'.'+@column);
  END
  ELSE IF @action IN(N'WIDEN',N'RATE CHECK')
  BEGIN
   SET @sql=N'IF EXISTS(SELECT 1 FROM dbo.'+QUOTENAME(@table)+N' WHERE '+QUOTENAME(@column)+N' IS NOT NULL AND (TRY_CONVERT('+@typeSql+N','+QUOTENAME(@column)+N') IS NULL OR TRY_CONVERT('+@typeSql+N','+QUOTENAME(@column)+N')<>'+QUOTENAME(@column)+N')) THROW 53013,N''Type conversion would lose existing values.'',1;'+
    N'ALTER TABLE dbo.'+QUOTENAME(@table)+N' ALTER COLUMN '+QUOTENAME(@column)+N' '+@typeSql+CASE WHEN @nullable=1 THEN N' NULL;' ELSE N' NOT NULL;' END;
   EXEC sys.sp_executesql @sql; INSERT #Actions VALUES(N'LOSSLESS TYPE CHANGE',@table+N'.'+@column);
  END;
  FETCH NEXT FROM column_work INTO @table,@column,@typeSql,@nullable,@identity,@default,@policy,@action;
 END;
 CLOSE column_work; DEALLOCATE column_work;

 -- Defaults from the reviewed schema are small literals, UTC timestamp functions, or bit conversions.
 -- Compare quoted strings without stripping their internal whitespace/parentheses.
 DECLARE default_work CURSOR LOCAL FAST_FORWARD FOR SELECT TableName,ColumnName,DefaultSql FROM #Columns WHERE DefaultSql IS NOT NULL ORDER BY TableName,ColumnName;
 OPEN default_work; FETCH NEXT FROM default_work INTO @table,@column,@default;
 WHILE @@FETCH_STATUS=0
 BEGIN
  SET @actual=NULL;
  SELECT @actual=dc.definition FROM sys.columns c JOIN sys.default_constraints dc ON dc.object_id=c.default_object_id WHERE c.object_id=OBJECT_ID(N'dbo.'+QUOTENAME(@table)) AND c.name=@column;
  IF @actual IS NULL
  BEGIN
   SET @sql=N'ALTER TABLE dbo.'+QUOTENAME(@table)+N' ADD DEFAULT '+@default+N' FOR '+QUOTENAME(@column)+N';';
   EXEC sys.sp_executesql @sql; INSERT #Actions VALUES(N'ADD DEFAULT',@table+N'.'+@column);
  END
  ELSE
  BEGIN
   SET @actualDefault=LTRIM(RTRIM(@actual)); SET @expectedDefault=LTRIM(RTRIM(@default));
   WHILE LEFT(@actualDefault,1)=N'(' AND RIGHT(@actualDefault,1)=N')' SET @actualDefault=LTRIM(RTRIM(SUBSTRING(@actualDefault,2,LEN(@actualDefault)-2)));
   WHILE LEFT(@expectedDefault,1)=N'(' AND RIGHT(@expectedDefault,1)=N')' SET @expectedDefault=LTRIM(RTRIM(SUBSTRING(@expectedDefault,2,LEN(@expectedDefault)-2)));
   IF LEFT(@expectedDefault,2)=N'N''' SET @expectedDefault=SUBSTRING(@expectedDefault,2,LEN(@expectedDefault));
   IF LEFT(@actualDefault,2)=N'N''' SET @actualDefault=SUBSTRING(@actualDefault,2,LEN(@actualDefault));
   IF LEFT(@expectedDefault,1)<>N''''
   BEGIN
    SET @actualDefault=LOWER(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(@actualDefault,N' ',N''),N'[',N''),N']',N''),N'(',N''),N')',N''));
    SET @expectedDefault=LOWER(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(@expectedDefault,N' ',N''),N'[',N''),N']',N''),N'(',N''),N')',N''));
    SET @actualDefault=REPLACE(@actualDefault,N'convertbit,',N''); SET @expectedDefault=REPLACE(@expectedDefault,N'convertbit,',N'');
    IF @actualDefault=N'0.0' SET @actualDefault=N'0'; IF @expectedDefault=N'0.0' SET @expectedDefault=N'0';
   END;
   IF @table=N'INVOICE' AND @column=N'Recovery_status' AND @actualDefault=N'''Unpaired''' AND @expectedDefault=N'''Unsettled'''
   BEGIN
    SELECT @object=dc.name FROM sys.columns c JOIN sys.default_constraints dc ON dc.object_id=c.default_object_id WHERE c.object_id=OBJECT_ID(N'dbo.INVOICE') AND c.name=N'Recovery_status';
    SET @sql=N'ALTER TABLE dbo.INVOICE DROP CONSTRAINT '+QUOTENAME(@object)+N'; ALTER TABLE dbo.INVOICE ADD DEFAULT N''Unsettled'' FOR Recovery_status;';
    EXEC sys.sp_executesql @sql; INSERT #Actions VALUES(N'UPGRADE LEGACY DEFAULT',N'INVOICE.Recovery_status; existing values retained');
    SET @actualDefault=@expectedDefault;
   END;
   IF @actualDefault<>@expectedDefault
   BEGIN SET @message=N'Incompatible default on '+@table+N'.'+@column+N'; review rather than overwrite.'; THROW 53014,@message,1; END;
  END;
  FETCH NEXT FROM default_work INTO @table,@column,@default;
 END;
 CLOSE default_work; DEALLOCATE default_work;

 RAISERROR(N'IRIS stage 3/7: validate primary keys and financial uniqueness',10,1) WITH NOWAIT;
 DECLARE key_work CURSOR LOCAL FAST_FORWARD FOR SELECT TableName,Name,Keys,GroupKeys FROM #Keys ORDER BY TableName;
 OPEN key_work; FETCH NEXT FROM key_work INTO @table,@object,@keys,@groups;
 WHILE @@FETCH_STATUS=0
 BEGIN
  SET @actualKeys=NULL;
  IF EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.'+QUOTENAME(@table)) AND is_primary_key=1 AND is_disabled=1)
   THROW 53015,N'A primary key is disabled; return metadata for review.',1;
  SELECT @actualKeys=STRING_AGG(CONVERT(nvarchar(max),QUOTENAME(c.name)+CASE WHEN ic.is_descending_key=1 THEN N' DESC' ELSE N'' END),N',') WITHIN GROUP(ORDER BY ic.key_ordinal)
  FROM sys.indexes i JOIN sys.index_columns ic ON ic.object_id=i.object_id AND ic.index_id=i.index_id AND ic.key_ordinal>0 JOIN sys.columns c ON c.object_id=ic.object_id AND c.column_id=ic.column_id
  WHERE i.object_id=OBJECT_ID(N'dbo.'+QUOTENAME(@table)) AND i.is_primary_key=1 AND i.is_disabled=0;
  IF @actualKeys IS NOT NULL AND @actualKeys<>@keys BEGIN SET @message=N'Incompatible primary key on '+@table; THROW 53015,@message,1; END;
  IF @actualKeys IS NULL
  BEGIN
   SET @sql=N'IF EXISTS(SELECT '+@groups+N' FROM dbo.'+QUOTENAME(@table)+N' GROUP BY '+@groups+N' HAVING COUNT_BIG(*)>1) THROW 53016,N''Duplicate primary key values; no repair attempted.'',1; ALTER TABLE dbo.'+QUOTENAME(@table)+N' ADD CONSTRAINT '+QUOTENAME(@object)+N' PRIMARY KEY ('+@keys+N');';
   EXEC sys.sp_executesql @sql; INSERT #Actions VALUES(N'ADD PRIMARY KEY',@table+N'.'+@object);
  END;
  FETCH NEXT FROM key_work INTO @table,@object,@keys,@groups;
 END;
 CLOSE key_work; DEALLOCATE key_work;
 DECLARE index_work CURSOR LOCAL FAST_FORWARD FOR SELECT TableName,Name,Keys,GroupKeys,IsUnique,Filter,Includes FROM #Indexes ORDER BY TableName,Name;
 OPEN index_work; FETCH NEXT FROM index_work INTO @table,@object,@keys,@groups,@unique,@filter,@includes;
 WHILE @@FETCH_STATUS=0
 BEGIN
  SET @indexId=NULL;SET @actualKeys=NULL;SET @actualFilter=NULL;SET @actualIncludes=NULL;
  SELECT @indexId=index_id,@actualFilter=filter_definition FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.'+QUOTENAME(@table)) AND name=@object;
  -- Known 20261009 upgrade: replace only this exact older uniqueness filter, transactionally.
  IF @table=N'RECEIPT_ALLOCATION' AND @object=N'UX_RECEIPT_ALLOCATION_receipt_invoice' AND @indexId IS NOT NULL AND @actualFilter=N'([id_invoice] IS NOT NULL)'
  BEGIN
   SELECT @actualKeys=STRING_AGG(CONVERT(nvarchar(max),QUOTENAME(c.name)),N',') WITHIN GROUP(ORDER BY ic.key_ordinal)
   FROM sys.index_columns ic JOIN sys.columns c ON c.object_id=ic.object_id AND c.column_id=ic.column_id WHERE ic.object_id=OBJECT_ID(N'dbo.RECEIPT_ALLOCATION') AND ic.index_id=@indexId AND ic.key_ordinal>0;
   IF @actualKeys<>N'[Id_bank_receipt],[id_invoice]' OR NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.RECEIPT_ALLOCATION') AND index_id=@indexId AND is_unique=1 AND is_disabled=0 AND type=2)
    THROW 53017,N'Unrecognized legacy receipt/invoice index; no replacement attempted.',1;
   EXEC(N'DROP INDEX UX_RECEIPT_ALLOCATION_receipt_invoice ON dbo.RECEIPT_ALLOCATION;');
   INSERT #Actions VALUES(N'REPLACE LEGACY INDEX',N'RECEIPT_ALLOCATION.UX_RECEIPT_ALLOCATION_receipt_invoice; active-row uniqueness');
   SET @indexId=NULL;
  END;
  IF @indexId IS NOT NULL
  BEGIN
   SELECT @actualKeys=STRING_AGG(CONVERT(nvarchar(max),QUOTENAME(c.name)+CASE WHEN ic.is_descending_key=1 THEN N' DESC' ELSE N'' END),N',') WITHIN GROUP(ORDER BY ic.key_ordinal)
   FROM sys.index_columns ic JOIN sys.columns c ON c.object_id=ic.object_id AND c.column_id=ic.column_id WHERE ic.object_id=OBJECT_ID(N'dbo.'+QUOTENAME(@table)) AND ic.index_id=@indexId AND ic.key_ordinal>0;
   SELECT @actualIncludes=STRING_AGG(CONVERT(nvarchar(max),QUOTENAME(c.name)),N',') FROM sys.index_columns ic JOIN sys.columns c ON c.object_id=ic.object_id AND c.column_id=ic.column_id WHERE ic.object_id=OBJECT_ID(N'dbo.'+QUOTENAME(@table)) AND ic.index_id=@indexId;
   IF @actualKeys<>@keys OR ISNULL(@actualFilter,N'')<>ISNULL(@filter,N'') OR
      EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.'+QUOTENAME(@table)) AND index_id=@indexId AND (is_unique<>@unique OR is_disabled=1 OR is_hypothetical=1)) OR
      EXISTS(SELECT 1 FROM STRING_SPLIT(@includes,N',') WHERE value<>N'' AND CHARINDEX(N','+value+N',',N','+ISNULL(@actualIncludes,N'')+N',')=0)
   BEGIN SET @message=N'Incompatible/disabled index '+@table+N'.'+@object+N'; no index was dropped.';THROW 53017,@message,1;END;
  END
  ELSE
  BEGIN
   -- Reuse an equivalent differently named index rather than duplicate its storage or uniqueness.
   SELECT TOP(1) @indexId=i.index_id FROM sys.indexes i
   CROSS APPLY(SELECT STRING_AGG(CONVERT(nvarchar(max),QUOTENAME(c.name)+CASE WHEN ic.is_descending_key=1 THEN N' DESC' ELSE N'' END),N',') WITHIN GROUP(ORDER BY ic.key_ordinal) AS KeyList FROM sys.index_columns ic JOIN sys.columns c ON c.object_id=ic.object_id AND c.column_id=ic.column_id WHERE ic.object_id=i.object_id AND ic.index_id=i.index_id AND ic.key_ordinal>0) k
   WHERE i.object_id=OBJECT_ID(N'dbo.'+QUOTENAME(@table)) AND i.is_unique=@unique AND i.is_disabled=0 AND i.is_hypothetical=0 AND k.KeyList=@keys AND ISNULL(i.filter_definition,N'')=ISNULL(@filter,N'') AND @includes=N'';
   IF @indexId IS NULL
   BEGIN
    IF @unique=1
    BEGIN
     SET @sql=N'IF EXISTS(SELECT '+@groups+N' FROM dbo.'+QUOTENAME(@table)+CASE WHEN @filter IS NULL THEN N'' ELSE N' WHERE '+@filter END+N' GROUP BY '+@groups+N' HAVING COUNT_BIG(*)>1) THROW 53018,N''Duplicate financial/index keys; no rows were changed.'',1;';
     EXEC sys.sp_executesql @sql;
    END;
    SET @sql=N'CREATE '+CASE WHEN @unique=1 THEN N'UNIQUE ' ELSE N'' END+N'INDEX '+QUOTENAME(@object)+N' ON dbo.'+QUOTENAME(@table)+N'('+@keys+N')'+CASE WHEN @includes=N'' THEN N'' ELSE N' INCLUDE('+@includes+N')' END+CASE WHEN @filter IS NULL THEN N'' ELSE N' WHERE '+@filter END+N';';
    EXEC sys.sp_executesql @sql; INSERT #Actions VALUES(N'ADD INDEX',@table+N'.'+@object);
   END;
  END;
  FETCH NEXT FROM index_work INTO @table,@object,@keys,@groups,@unique,@filter,@includes;
 END;
 CLOSE index_work; DEALLOCATE index_work;
 -- Known 20261021 upgrade: the obsolete two-key remittance index blocks source-aware Avoir decomposition.
 IF EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.REMITTANCE_REF') AND name=N'UX_REMITTANCE_REF_allocation_panel')
 BEGIN
  SELECT @indexId=index_id,@actualFilter=filter_definition FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.REMITTANCE_REF') AND name=N'UX_REMITTANCE_REF_allocation_panel';
  SELECT @actualKeys=STRING_AGG(CONVERT(nvarchar(max),QUOTENAME(c.name)),N',') WITHIN GROUP(ORDER BY ic.key_ordinal)
  FROM sys.index_columns ic JOIN sys.columns c ON c.object_id=ic.object_id AND c.column_id=ic.column_id WHERE ic.object_id=OBJECT_ID(N'dbo.REMITTANCE_REF') AND ic.index_id=@indexId AND ic.key_ordinal>0;
  IF @actualKeys<>N'[Id_receipt_allocation],[Id_panel]' OR @actualFilter<>N'([Id_receipt_allocation] IS NOT NULL AND [Id_panel] IS NOT NULL)' OR
   NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.REMITTANCE_REF') AND index_id=@indexId AND is_unique=1 AND is_disabled=0 AND type=2)
   THROW 53017,N'Unrecognized obsolete remittance index; no replacement attempted.',1;
  EXEC(N'DROP INDEX UX_REMITTANCE_REF_allocation_panel ON dbo.REMITTANCE_REF;');
  INSERT #Actions VALUES(N'RETIRE LEGACY INDEX',N'REMITTANCE_REF.UX_REMITTANCE_REF_allocation_panel; source-aware replacement validated');
 END;

 RAISERROR(N'IRIS stage 4/7: validate orphaned references and trusted foreign keys',10,1) WITH NOWAIT;
 DECLARE fk_work CURSOR LOCAL FAST_FORWARD FOR SELECT TableName,Name,Keys,Target,TargetKeys,DeleteAction,UpdateAction,Predicate,NotNull,ParentFirst FROM #Fks ORDER BY TableName,Name;
 OPEN fk_work; FETCH NEXT FROM fk_work INTO @table,@object,@keys,@target,@targetKeys,@delete,@update,@predicate,@notNull,@first;
 WHILE @@FETCH_STATUS=0
 BEGIN
  SET @indexId=NULL;
  SELECT TOP(1) @indexId=f.object_id FROM sys.foreign_keys f
  CROSS APPLY(SELECT STRING_AGG(CONVERT(nvarchar(max),QUOTENAME(COL_NAME(fc.parent_object_id,fc.parent_column_id))),N',') WITHIN GROUP(ORDER BY fc.constraint_column_id) ChildKeys,STRING_AGG(CONVERT(nvarchar(max),QUOTENAME(COL_NAME(fc.referenced_object_id,fc.referenced_column_id))),N',') WITHIN GROUP(ORDER BY fc.constraint_column_id) ParentKeys FROM sys.foreign_key_columns fc WHERE fc.constraint_object_id=f.object_id) k
  WHERE f.parent_object_id=OBJECT_ID(N'dbo.'+QUOTENAME(@table)) AND f.referenced_object_id=OBJECT_ID(N'dbo.'+QUOTENAME(@target)) AND k.ChildKeys=@keys AND k.ParentKeys=@targetKeys AND f.delete_referential_action_desc=@delete AND f.update_referential_action_desc=@update AND f.is_disabled=0 AND f.is_not_trusted=0
  ORDER BY CASE WHEN f.name=@object THEN 0 ELSE 1 END;
  IF EXISTS(SELECT 1 FROM sys.foreign_keys WHERE parent_object_id=OBJECT_ID(N'dbo.'+QUOTENAME(@table)) AND name=@object AND object_id<>ISNULL(@indexId,0))
  BEGIN SET @message=N'Incompatible/untrusted foreign key '+@table+N'.'+@object;THROW 53019,@message,1;END;
  SET @sql=N'IF EXISTS(SELECT 1 FROM dbo.'+QUOTENAME(@table)+N' c LEFT JOIN dbo.'+QUOTENAME(@target)+N' p ON '+@predicate+N' WHERE '+@notNull+N' AND p.'+QUOTENAME(@first)+N' IS NULL) THROW 53020,N''Orphaned reference; no financial links were repaired.'',1;';
  EXEC sys.sp_executesql @sql;
  IF @indexId IS NULL
  BEGIN
   SET @sql=N'ALTER TABLE dbo.'+QUOTENAME(@table)+N' WITH CHECK ADD CONSTRAINT '+QUOTENAME(@object)+N' FOREIGN KEY('+@keys+N') REFERENCES dbo.'+QUOTENAME(@target)+N'('+@targetKeys+N') ON DELETE '+REPLACE(@delete,N'_',N' ')+N' ON UPDATE '+REPLACE(@update,N'_',N' ')+N';';
   EXEC sys.sp_executesql @sql; INSERT #Actions VALUES(N'ADD FOREIGN KEY',@table+N'.'+@object);
  END;
  FETCH NEXT FROM fk_work INTO @table,@object,@keys,@target,@targetKeys,@delete,@update,@predicate,@notNull,@first;
 END;
 CLOSE fk_work; DEALLOCATE fk_work;

 RAISERROR(N'IRIS stage 5/7: validate financial and operational check constraints',10,1) WITH NOWAIT;
 DECLARE check_work CURSOR LOCAL FAST_FORWARD FOR SELECT TableName,Name,Definition FROM #Checks ORDER BY TableName,Name;
 OPEN check_work; FETCH NEXT FROM check_work INTO @table,@object,@definition;
 WHILE @@FETCH_STATUS=0
 BEGIN
  SET @actual=NULL;
  SELECT @actual=definition FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID(N'dbo.'+QUOTENAME(@table)) AND name=@object AND is_disabled=0 AND is_not_trusted=0;
  IF EXISTS(SELECT 1 FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID(N'dbo.'+QUOTENAME(@table)) AND name=@object) AND (@actual IS NULL OR @actual<>@definition)
  BEGIN SET @message=N'Incompatible/untrusted check '+@table+N'.'+@object+N'. Return metadata for review; do not overwrite it.';THROW 53021,@message,1;END;
  SET @sql=N'IF EXISTS(SELECT 1 FROM dbo.'+QUOTENAME(@table)+N' WHERE NOT ('+@definition+N')) THROW 53022,N''Existing rows violate a required check; no repair attempted.'',1;';
  EXEC sys.sp_executesql @sql;
  IF @actual IS NULL
  BEGIN
   SET @sql=N'ALTER TABLE dbo.'+QUOTENAME(@table)+N' WITH CHECK ADD CONSTRAINT '+QUOTENAME(@object)+N' CHECK '+@definition+N';';
   EXEC sys.sp_executesql @sql; INSERT #Actions VALUES(N'ADD CHECK',@table+N'.'+@object);
  END;
  FETCH NEXT FROM check_work INTO @table,@object,@definition;
 END;
 CLOSE check_work; DEALLOCATE check_work;

 RAISERROR(N'IRIS stage 6/7: apply only the explicitly chosen currency policy',10,1) WITH NOWAIT;
 EXEC sys.sp_executesql @ReviewSql;
 IF EXISTS(SELECT 1 FROM #DataReview WHERE RowsRequiringReview>0)
 BEGIN SELECT * FROM #DataReview;THROW 53032,N'Legacy claim/closing/brokerage records require separate review; financial repair migrations were NOT replayed.',1;END;
 IF @xofCount=0 AND @XofAction=N'ADD_XOF_KEEP_LEGACY'
 BEGIN
  INSERT dbo.CURRENCY(currency_code,currency_symbol,name,decimal_places,is_default,is_active,country)
  VALUES(N'XOF',N'XOF',N'West African CFA franc',0,0,1,N'West Africa');
  SET @currencyDelta=1;
  INSERT #Actions VALUES(N'INSERT REFERENCE',N'CURRENCY.XOF; all existing IDs and legacy rows retained');
 END;
 IF @xofCount=0 AND @XofAction=N'RENAME_REVIEWED_LEGACY'
 BEGIN
  UPDATE dbo.CURRENCY SET currency_code=N'XOF',currency_symbol=N'XOF' WHERE id_currency=@ReviewedLegacyCurrencyId;
  IF @@ROWCOUNT<>1 THROW 53023,N'Expected one reviewed currency row.',1;
  INSERT #Actions VALUES(N'APPROVED REFERENCE RENAME',N'CURRENCY ID '+CONVERT(nvarchar(20),@ReviewedLegacyCurrencyId)+N'; FKs and snapshots unchanged');
 END;

 RAISERROR(N'IRIS stage 7/7: final schema and data-preservation verification',10,1) WITH NOWAIT;
 IF EXISTS(SELECT 1 FROM #Columns e LEFT JOIN sys.columns c ON c.object_id=OBJECT_ID(N'dbo.'+QUOTENAME(e.TableName)) AND c.name=e.ColumnName WHERE c.column_id IS NULL)
  THROW 53024,N'A required application column is still missing.',1;
 IF EXISTS(SELECT 1 FROM sys.foreign_keys f JOIN #Tables t ON f.parent_object_id=OBJECT_ID(N'dbo.'+QUOTENAME(t.TableName)) WHERE f.is_disabled=1 OR f.is_not_trusted=1)
  THROW 53025,N'An application relationship is disabled or untrusted.',1;
 IF EXISTS(SELECT 1 FROM sys.check_constraints c JOIN #Tables t ON c.parent_object_id=OBJECT_ID(N'dbo.'+QUOTENAME(t.TableName)) WHERE c.is_disabled=1 OR c.is_not_trusted=1)
  THROW 53026,N'An application check constraint is disabled or untrusted.',1;
 IF NOT EXISTS(SELECT 1 FROM dbo.CURRENCY WHERE UPPER(LTRIM(RTRIM(currency_code)))=N'XOF' AND decimal_places=0)
  THROW 53027,N'XOF reference verification failed.',1;
 -- JSON fields remain historical snapshots; never regenerate them from current rates/shares.
 EXEC(N'IF EXISTS(SELECT 1 FROM dbo.PROP_STATEMENT WHERE CalculationInputs IS NOT NULL AND ISJSON(CalculationInputs)<>1) THROW 53028,N''Existing proportional calculation-input JSON is invalid; review separately.'',1;');
 EXEC(N'IF EXISTS(SELECT 1 FROM dbo.PROP_STATEMENT s CROSS APPLY OPENJSON(s.CalculationInputs,''$.EntryBreakdowns'') d WHERE d.[key] NOT IN(N''Premium'',N''PaidLosses'') OR d.[type]<>4) THROW 53028,N''Existing statement EntryBreakdowns metadata is incompatible; historical JSON was not rewritten.'',1;');
 DECLARE row_verify CURSOR LOCAL FAST_FORWARD FOR SELECT TableName,RowsBefore,IdentityBefore FROM #BeforeRows ORDER BY TableName;
 OPEN row_verify; FETCH NEXT FROM row_verify INTO @table,@count,@idBefore;
 WHILE @@FETCH_STATUS=0
 BEGIN
  SET @sql=N'IF (SELECT COUNT_BIG(*) FROM dbo.'+QUOTENAME(@table)+N')<>@n THROW 53029,N''Existing table row count changed unexpectedly.'',1;';
  SET @count=@count+CASE WHEN @table=N'CURRENCY' THEN @currencyDelta ELSE 0 END;
  EXEC sys.sp_executesql @sql,N'@n bigint',@n=@count;
  IF NOT(@table=N'CURRENCY' AND @currencyDelta=1) AND ISNULL(IDENT_CURRENT(N'dbo.'+QUOTENAME(@table)),-1)<>ISNULL(@idBefore,-1)
   THROW 53030,N'An existing identity counter changed unexpectedly.',1;
  FETCH NEXT FROM row_verify INTO @table,@count,@idBefore;
 END;
 CLOSE row_verify; DEALLOCATE row_verify;
 DECLARE money_verify CURSOR LOCAL FAST_FORWARD FOR SELECT TableName,ColumnName,TotalBefore FROM #BeforeMoney ORDER BY TableName,ColumnName;
 OPEN money_verify; FETCH NEXT FROM money_verify INTO @table,@column,@before;
 WHILE @@FETCH_STATUS=0
 BEGIN
  SET @sql=N'SELECT @a=SUM(CONVERT(decimal(38,8),'+QUOTENAME(@column)+N')) FROM dbo.'+QUOTENAME(@table)+N';';
  EXEC sys.sp_executesql @sql,N'@a decimal(38,8) OUTPUT',@amount OUTPUT;
  IF @amount<>@before OR (@amount IS NULL AND @before IS NOT NULL) OR (@amount IS NOT NULL AND @before IS NULL)
   THROW 53031,N'An existing financial/numeric total changed unexpectedly.',1;
  FETCH NEXT FROM money_verify INTO @table,@column,@before;
 END;
 CLOSE money_verify; DEALLOCATE money_verify;
 COMMIT TRANSACTION;
 SELECT N'UPGRADE_COMMITTED_SCHEMA_AND_PRESERVATION_PASS' AS Result,DB_NAME() AS DatabaseName;
 SELECT Step,Operation,ObjectName FROM #Actions ORDER BY Step;
 SELECT COUNT(*) AS PersistentActionsApplied FROM #Actions;
 SELECT TableName,RowsBefore,IdentityBefore FROM #BeforeRows ORDER BY TableName;
 SELECT COUNT(*) AS FinancialTotalsVerified FROM #BeforeMoney;
 SELECT COUNT(*) AS RequiredApplicationTablesVerified FROM #Tables;
 SELECT id_currency,currency_code,currency_symbol,decimal_places,is_default,is_active FROM dbo.CURRENCY WHERE UPPER(LTRIM(RTRIM(currency_code))) IN(N'XOF',N'FCFA',N'FFCA') ORDER BY id_currency;
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
 SELECT N'UPGRADE_FAILED_TRANSACTION_ROLLED_BACK' AS Result,ERROR_NUMBER() AS ErrorNumber,ERROR_MESSAGE() AS ErrorMessage,@table AS ReviewTable,@column AS ReviewColumn,@object AS ReviewObject;
 THROW;
END CATCH;
-- Recovery: retain additive schema/history when rolling back application images.
-- A verified backup restore is a separate outage operation and loses all writes after that backup.
