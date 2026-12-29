-- Proportional Treaty additive deployment. Back up the target database before execution.
-- Run explicitly against the intended test/development database; no database switch or historic migrations.
SET XACT_ABORT ON;
BEGIN TRANSACTION;
DECLARE @lockResult int;
EXEC @lockResult=sys.sp_getapplock @Resource=N'IRIS_Proportional_20261125',@LockMode=N'Exclusive',@LockOwner=N'Transaction',@LockTimeout=30000;
IF @lockResult<0 THROW 51000, 'Unable to acquire deployment lock.',1;

IF EXISTS(SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.CONTRACT_TREATY_PROP') AND name=N'Pc_expense_loading' AND scale<8)
BEGIN
 IF EXISTS(SELECT 1 FROM dbo.CONTRACT_TREATY_PROP WHERE ABS([Pc_expense_loading])>99999999999) THROW 51001,'Existing percentage exceeds supported precision; no values were changed.',1;
 ALTER TABLE dbo.CONTRACT_TREATY_PROP ALTER COLUMN [Pc_expense_loading] decimal(19,8) NULL;
END;

IF EXISTS(SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID(N'dbo.CONTRACT_TREATY_PROP') AND name=N'Pc_loss_ratio_max' AND scale<8)
BEGIN
 IF EXISTS(SELECT 1 FROM dbo.CONTRACT_TREATY_PROP WHERE ABS([Pc_loss_ratio_max])>99999999999) THROW 51001,'Existing percentage exceeds supported precision; no values were changed.',1;
 ALTER TABLE dbo.CONTRACT_TREATY_PROP ALTER COLUMN [Pc_loss_ratio_max] decimal(19,8) NULL;
END;

IF COL_LENGTH(N'dbo.CONTRACT_TREATY_PROP',N'LimitOfLiability') IS NULL
 ALTER TABLE dbo.[CONTRACT_TREATY_PROP] ADD [LimitOfLiability] decimal(19,4) NULL;

IF COL_LENGTH(N'dbo.CONTRACT_TREATY_PROP',N'ShareBasis') IS NULL
 ALTER TABLE dbo.[CONTRACT_TREATY_PROP] ADD [ShareBasis] nvarchar(10) NOT NULL CONSTRAINT [DF_CONTRACT_TREATY_PROP_ShareBasis] DEFAULT (N'Signed') WITH VALUES;

IF COL_LENGTH(N'dbo.CONTRACT_TREATY_PROP',N'PremiumBase') IS NULL
 ALTER TABLE dbo.[CONTRACT_TREATY_PROP] ADD [PremiumBase] nvarchar(30) NOT NULL CONSTRAINT [DF_CONTRACT_TREATY_PROP_PremiumBase] DEFAULT (N'Premium') WITH VALUES;

IF COL_LENGTH(N'dbo.CONTRACT_TREATY_PROP',N'ClaimReserveBase') IS NULL
 ALTER TABLE dbo.[CONTRACT_TREATY_PROP] ADD [ClaimReserveBase] nvarchar(30) NULL;

IF COL_LENGTH(N'dbo.CONTRACT_TREATY_PROP',N'LossRatioBase') IS NULL
 ALTER TABLE dbo.[CONTRACT_TREATY_PROP] ADD [LossRatioBase] nvarchar(30) NULL;

IF COL_LENGTH(N'dbo.CONTRACT_TREATY_PROP',N'DeficitYears') IS NULL
 ALTER TABLE dbo.[CONTRACT_TREATY_PROP] ADD [DeficitYears] int NULL;

IF COL_LENGTH(N'dbo.CONTRACT_TREATY_PROP',N'DeficitUnlimited') IS NULL
 ALTER TABLE dbo.[CONTRACT_TREATY_PROP] ADD [DeficitUnlimited] bit NOT NULL CONSTRAINT [DF_CONTRACT_TREATY_PROP_DeficitUnlimited] DEFAULT (0) WITH VALUES;

IF COL_LENGTH(N'dbo.CONTRACT_TREATY_PROP',N'Version') IS NULL
 ALTER TABLE dbo.[CONTRACT_TREATY_PROP] ADD [Version] bigint NOT NULL CONSTRAINT [DF_CONTRACT_TREATY_PROP_Version] DEFAULT (0) WITH VALUES;

IF COL_LENGTH(N'dbo.CONTRACT_TREATY_PROP',N'CreatedAt') IS NULL
 ALTER TABLE dbo.[CONTRACT_TREATY_PROP] ADD [CreatedAt] datetime2 NULL;

IF COL_LENGTH(N'dbo.CONTRACT_TREATY_PROP',N'CreatedBy') IS NULL
 ALTER TABLE dbo.[CONTRACT_TREATY_PROP] ADD [CreatedBy] nvarchar(max) NULL;

IF COL_LENGTH(N'dbo.CONTRACT_TREATY_PROP',N'UpdatedAt') IS NULL
 ALTER TABLE dbo.[CONTRACT_TREATY_PROP] ADD [UpdatedAt] datetime2 NULL;

IF COL_LENGTH(N'dbo.CONTRACT_TREATY_PROP',N'UpdatedBy') IS NULL
 ALTER TABLE dbo.[CONTRACT_TREATY_PROP] ADD [UpdatedBy] nvarchar(max) NULL;

IF COL_LENGTH(N'dbo.CONTRACT_TREATY_PROP_SURPLUS',N'LimitCapacity') IS NULL
 ALTER TABLE dbo.[CONTRACT_TREATY_PROP_SURPLUS] ADD [LimitCapacity] decimal(19,4) NULL;

IF COL_LENGTH(N'dbo.CONTRACT_TREATY_PROP_SURPLUS',N'CoInsurancePct') IS NULL
 ALTER TABLE dbo.[CONTRACT_TREATY_PROP_SURPLUS] ADD [CoInsurancePct] decimal(19,8) NULL;

IF COL_LENGTH(N'dbo.REMITTANCE_REF',N'ProportionalStatementId') IS NULL
 ALTER TABLE dbo.[REMITTANCE_REF] ADD [ProportionalStatementId] int NULL;

IF COL_LENGTH(N'dbo.REMITTANCE_REF',N'ProportionalBrokerageAmount') IS NULL
 ALTER TABLE dbo.[REMITTANCE_REF] ADD [ProportionalBrokerageAmount] decimal(19,4) NULL;

IF COL_LENGTH(N'dbo.REMITTANCE_REF',N'ProportionalOtherDeductions') IS NULL
 ALTER TABLE dbo.[REMITTANCE_REF] ADD [ProportionalOtherDeductions] decimal(19,4) NULL;

IF COL_LENGTH(N'dbo.REMITTANCE_REF',N'ProportionalValidated') IS NULL
 ALTER TABLE dbo.[REMITTANCE_REF] ADD [ProportionalValidated] bit NOT NULL CONSTRAINT [DF_REMITTANCE_REF_ProportionalValidated] DEFAULT (0) WITH VALUES;

IF OBJECT_ID(N'dbo.PROP_FREQUENCY',N'U') IS NULL
BEGIN
CREATE TABLE [PROP_FREQUENCY] (
    [PropId] int NOT NULL,
    [Frequency] nvarchar(max) NOT NULL,
    [StatementDelayUnit] nvarchar(max) NOT NULL,
    [StatementDelay] int NOT NULL,
    [SettlementDelayUnit] nvarchar(max) NOT NULL,
    [SettlementDelay] int NOT NULL,
    [CreatedAt] datetime2 NOT NULL,
    [CreatedBy] nvarchar(450) NOT NULL,
    [UpdatedAt] datetime2 NULL,
    [UpdatedBy] nvarchar(450) NULL,
    CONSTRAINT [PK_PROP_FREQUENCY] PRIMARY KEY ([PropId]),
    CONSTRAINT [FK_PROP_FREQUENCY_CONTRACT_TREATY_PROP_PropId] FOREIGN KEY ([PropId]) REFERENCES [CONTRACT_TREATY_PROP] ([Id_contract_treaty_prop])
);
END;

IF OBJECT_ID(N'dbo.PROP_RESERVE_CONFIG',N'U') IS NULL
BEGIN
CREATE TABLE [PROP_RESERVE_CONFIG] (
    [PropId] int NOT NULL,
    [Kind] nvarchar(10) NOT NULL,
    [RatePct] decimal(19,8) NULL,
    [ReleaseTiming] nvarchar(max) NOT NULL,
    [InterestPct] decimal(19,8) NULL,
    [TaxPct] decimal(19,8) NULL,
    [CreatedAt] datetime2 NOT NULL,
    [CreatedBy] nvarchar(450) NOT NULL,
    [UpdatedAt] datetime2 NULL,
    [UpdatedBy] nvarchar(450) NULL,
    CONSTRAINT [PK_PROP_RESERVE_CONFIG] PRIMARY KEY ([PropId], [Kind]),
    CONSTRAINT [FK_PROP_RESERVE_CONFIG_CONTRACT_TREATY_PROP_PropId] FOREIGN KEY ([PropId]) REFERENCES [CONTRACT_TREATY_PROP] ([Id_contract_treaty_prop])
);
END;

IF OBJECT_ID(N'dbo.PROP_STATEMENT',N'U') IS NULL
BEGIN
CREATE TABLE [PROP_STATEMENT] (
    [Id] int NOT NULL IDENTITY,
    [PropId] int NOT NULL,
    [Number] int NOT NULL,
    [PeriodStart] date NOT NULL,
    [PeriodEnd] date NOT NULL,
    [ExpectedStatementDate] date NOT NULL,
    [ExpectedSettlementDate] date NOT NULL,
    [ReceivingDate] date NULL,
    [DraftReceivingDate] date NULL,
    [SettledDate] date NULL,
    [Status] nvarchar(max) NOT NULL,
    [IsAt100Percent] bit NOT NULL,
    [AppliedShareBasis] nvarchar(max) NOT NULL,
    [AppliedSharePct] decimal(19,8) NULL,
    [TotalCredit] decimal(19,4) NOT NULL,
    [TotalDebit] decimal(19,4) NOT NULL,
    [Balance] decimal(19,4) NOT NULL,
    [ShareAmount] decimal(19,4) NULL,
    [AmountAt100Percent] decimal(19,4) NULL,
    [CalculationInputs] nvarchar(max) NULL,
    [CalculationBreakdown] nvarchar(max) NULL,
    [LastReminderAt] datetime2 NULL,
    [ReminderIntervalDays] int NOT NULL,
    [PremiumReference] nvarchar(max) NULL,
    [ClosingIssueDate] date NULL,
    [CreatedAt] datetime2 NOT NULL,
    [CreatedBy] nvarchar(450) NOT NULL,
    [UpdatedAt] datetime2 NULL,
    [UpdatedBy] nvarchar(450) NULL,
    CONSTRAINT [PK_PROP_STATEMENT] PRIMARY KEY ([Id]),
    CONSTRAINT [FK_PROP_STATEMENT_CONTRACT_TREATY_PROP_PropId] FOREIGN KEY ([PropId]) REFERENCES [CONTRACT_TREATY_PROP] ([Id_contract_treaty_prop])
);
END;

IF OBJECT_ID(N'dbo.PROP_DEFICIT',N'U') IS NULL
BEGIN
CREATE TABLE [PROP_DEFICIT] (
    [Id] int NOT NULL IDENTITY,
    [PropId] int NOT NULL,
    [OriginStatementId] int NOT NULL,
    [OriginPeriodStart] date NOT NULL,
    [OriginPeriodEnd] date NOT NULL,
    [ExpiresOn] date NULL,
    [OriginalAmount] decimal(19,4) NOT NULL,
    [RemainingAmount] decimal(19,4) NOT NULL,
    [ConsumedAmount] decimal(19,4) NOT NULL,
    [IsAt100Percent] bit NOT NULL,
    [Status] nvarchar(max) NOT NULL,
    [CreatedAt] datetime2 NOT NULL,
    [CreatedBy] nvarchar(450) NOT NULL,
    [UpdatedAt] datetime2 NULL,
    [UpdatedBy] nvarchar(450) NULL,
    CONSTRAINT [PK_PROP_DEFICIT] PRIMARY KEY ([Id]),
    CONSTRAINT [FK_PROP_DEFICIT_CONTRACT_TREATY_PROP_PropId] FOREIGN KEY ([PropId]) REFERENCES [CONTRACT_TREATY_PROP] ([Id_contract_treaty_prop]),
    CONSTRAINT [FK_PROP_DEFICIT_PROP_STATEMENT_OriginStatementId] FOREIGN KEY ([OriginStatementId]) REFERENCES [PROP_STATEMENT] ([Id])
);
END;

IF OBJECT_ID(N'dbo.PROP_RETAINED_RESERVE',N'U') IS NULL
BEGIN
CREATE TABLE [PROP_RETAINED_RESERVE] (
    [Id] int NOT NULL IDENTITY,
    [StatementId] int NOT NULL,
    [Kind] nvarchar(10) NOT NULL,
    [BaseAmount] decimal(19,4) NULL,
    [CalculatedAmount] decimal(19,4) NULL,
    [ValueSource] nvarchar(max) NOT NULL,
    [RatePct] decimal(19,8) NOT NULL,
    [OriginalAmount] decimal(19,4) NOT NULL,
    [ReleasedAmount] decimal(19,4) NOT NULL,
    [IsAt100Percent] bit NOT NULL,
    [ReleaseTiming] nvarchar(max) NOT NULL,
    [DueStatementNumber] int NULL,
    [DuePeriodStart] date NULL,
    [RetainedOn] date NULL,
    [InterestPct] decimal(19,8) NULL,
    [TaxPct] decimal(19,8) NULL,
    [Status] nvarchar(max) NOT NULL,
    [CreatedAt] datetime2 NOT NULL,
    [CreatedBy] nvarchar(450) NOT NULL,
    [UpdatedAt] datetime2 NULL,
    [UpdatedBy] nvarchar(450) NULL,
    CONSTRAINT [PK_PROP_RETAINED_RESERVE] PRIMARY KEY ([Id]),
    CONSTRAINT [FK_PROP_RETAINED_RESERVE_PROP_STATEMENT_StatementId] FOREIGN KEY ([StatementId]) REFERENCES [PROP_STATEMENT] ([Id])
);
END;

IF OBJECT_ID(N'dbo.PROP_STATEMENT_ENTRY',N'U') IS NULL
BEGIN
CREATE TABLE [PROP_STATEMENT_ENTRY] (
    [StatementId] int NOT NULL,
    [Code] nvarchar(40) NOT NULL,
    [Amount] decimal(19,4) NOT NULL,
    [IsManualOverride] bit NOT NULL,
    [ValueSource] nvarchar(max) NOT NULL,
    [CreatedAt] datetime2 NOT NULL,
    [CreatedBy] nvarchar(450) NOT NULL,
    [UpdatedAt] datetime2 NULL,
    [UpdatedBy] nvarchar(450) NULL,
    CONSTRAINT [PK_PROP_STATEMENT_ENTRY] PRIMARY KEY ([StatementId], [Code]),
    CONSTRAINT [FK_PROP_STATEMENT_ENTRY_PROP_STATEMENT_StatementId] FOREIGN KEY ([StatementId]) REFERENCES [PROP_STATEMENT] ([Id]) ON DELETE CASCADE
);
END;

IF OBJECT_ID(N'dbo.PROP_DEFICIT_USE',N'U') IS NULL
BEGIN
CREATE TABLE [PROP_DEFICIT_USE] (
    [Id] int NOT NULL IDENTITY,
    [DeficitId] int NOT NULL,
    [StatementId] int NOT NULL,
    [Amount] decimal(19,4) NOT NULL,
    [CreatedAt] datetime2 NOT NULL,
    [CreatedBy] nvarchar(450) NOT NULL,
    CONSTRAINT [PK_PROP_DEFICIT_USE] PRIMARY KEY ([Id]),
    CONSTRAINT [FK_PROP_DEFICIT_USE_PROP_DEFICIT_DeficitId] FOREIGN KEY ([DeficitId]) REFERENCES [PROP_DEFICIT] ([Id]),
    CONSTRAINT [FK_PROP_DEFICIT_USE_PROP_STATEMENT_StatementId] FOREIGN KEY ([StatementId]) REFERENCES [PROP_STATEMENT] ([Id])
);
END;

IF OBJECT_ID(N'dbo.PROP_RESERVE_RELEASE',N'U') IS NULL
BEGIN
CREATE TABLE [PROP_RESERVE_RELEASE] (
    [Id] int NOT NULL IDENTITY,
    [StatementId] int NOT NULL,
    [RetentionId] int NOT NULL,
    [Amount] decimal(19,4) NOT NULL,
    [InterestAmount] decimal(19,4) NOT NULL,
    [TaxAmount] decimal(19,4) NOT NULL,
    [ValueSource] nvarchar(max) NOT NULL,
    [CreatedAt] datetime2 NOT NULL,
    [CreatedBy] nvarchar(450) NOT NULL,
    CONSTRAINT [PK_PROP_RESERVE_RELEASE] PRIMARY KEY ([Id]),
    CONSTRAINT [FK_PROP_RESERVE_RELEASE_PROP_RETAINED_RESERVE_RetentionId] FOREIGN KEY ([RetentionId]) REFERENCES [PROP_RETAINED_RESERVE] ([Id]),
    CONSTRAINT [FK_PROP_RESERVE_RELEASE_PROP_STATEMENT_StatementId] FOREIGN KEY ([StatementId]) REFERENCES [PROP_STATEMENT] ([Id])
);
END;

IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.PROP_DEFICIT') AND name=N'IX_PROP_DEFICIT_OriginStatementId')
 CREATE UNIQUE INDEX [IX_PROP_DEFICIT_OriginStatementId] ON [PROP_DEFICIT] ([OriginStatementId]);

IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.PROP_DEFICIT') AND name=N'IX_PROP_DEFICIT_PropId')
 CREATE INDEX [IX_PROP_DEFICIT_PropId] ON [PROP_DEFICIT] ([PropId]);

IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.PROP_DEFICIT_USE') AND name=N'IX_PROP_DEFICIT_USE_DeficitId_StatementId')
 CREATE UNIQUE INDEX [IX_PROP_DEFICIT_USE_DeficitId_StatementId] ON [PROP_DEFICIT_USE] ([DeficitId], [StatementId]);

IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.PROP_DEFICIT_USE') AND name=N'IX_PROP_DEFICIT_USE_StatementId')
 CREATE INDEX [IX_PROP_DEFICIT_USE_StatementId] ON [PROP_DEFICIT_USE] ([StatementId]);

IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.PROP_RESERVE_RELEASE') AND name=N'IX_PROP_RESERVE_RELEASE_RetentionId')
 CREATE INDEX [IX_PROP_RESERVE_RELEASE_RetentionId] ON [PROP_RESERVE_RELEASE] ([RetentionId]);

IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.PROP_RESERVE_RELEASE') AND name=N'IX_PROP_RESERVE_RELEASE_StatementId')
 CREATE INDEX [IX_PROP_RESERVE_RELEASE_StatementId] ON [PROP_RESERVE_RELEASE] ([StatementId]);

IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.PROP_RETAINED_RESERVE') AND name=N'IX_PROP_RETAINED_RESERVE_StatementId_Kind')
 CREATE UNIQUE INDEX [IX_PROP_RETAINED_RESERVE_StatementId_Kind] ON [PROP_RETAINED_RESERVE] ([StatementId], [Kind]);

IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.PROP_STATEMENT') AND name=N'IX_PROP_STATEMENT_PropId_Number')
 CREATE UNIQUE INDEX [IX_PROP_STATEMENT_PropId_Number] ON [PROP_STATEMENT] ([PropId], [Number]);

IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID(N'dbo.REMITTANCE_REF') AND name=N'UX_PROP_CLOSING_statement_panel')
 EXEC(N'CREATE UNIQUE INDEX [UX_PROP_CLOSING_statement_panel] ON [REMITTANCE_REF] ([ProportionalStatementId], [Id_panel]) WHERE [ProportionalStatementId] IS NOT NULL AND [is_active] = 1;');

IF NOT EXISTS(SELECT 1 FROM sys.foreign_keys WHERE name=N'FK_REMITTANCE_REF_PROP_STATEMENT_ProportionalStatementId')
 ALTER TABLE dbo.REMITTANCE_REF WITH CHECK ADD CONSTRAINT FK_REMITTANCE_REF_PROP_STATEMENT_ProportionalStatementId FOREIGN KEY(ProportionalStatementId) REFERENCES dbo.PROP_STATEMENT(Id);

COMMIT TRANSACTION;
