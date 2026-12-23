-- Read-only POST-deployment check; baseline readiness plus new incremental schema.
SET NOCOUNT ON;
IF COL_LENGTH('dbo.CONTRACT_XOL_TERMS','ActiveLayerId') IS NULL OR OBJECT_ID('dbo.XOL_LAYER_ACTIVATION','U') IS NULL
 THROW 51000,'Apply 20261222_xol_layer_activation.sql before the new application.',1;
IF COL_LENGTH('dbo.XOL_INSTALLMENT','LastReminderAt') IS NULL OR COL_LENGTH('dbo.XOL_INSTALLMENT','ReminderIntervalDays') IS NULL
 THROW 51001,'Apply 20261222_xol_installment_reminders.sql before starting the reminder worker.',1;
IF NOT EXISTS(SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID('dbo.XOL_INSTALLMENT') AND name='LastReminderAt' AND TYPE_NAME(system_type_id)='datetime2' AND is_nullable=1)
 OR NOT EXISTS(SELECT 1 FROM sys.columns WHERE object_id=OBJECT_ID('dbo.XOL_INSTALLMENT') AND name='ReminderIntervalDays' AND TYPE_NAME(system_type_id)='int' AND is_nullable=0)
 THROW 51002,'Reminder columns are incompatible.',1;
IF EXISTS(SELECT 1 FROM sys.foreign_keys WHERE parent_object_id IN(OBJECT_ID('dbo.XOL_LAYER_ACTIVATION'),OBJECT_ID('dbo.CONTRACT_XOL_TERMS')) AND (is_disabled=1 OR is_not_trusted=1))
 THROW 51003,'XOL operational relationship is untrusted or disabled.',1;
IF EXISTS(SELECT 1 FROM dbo.CONTRACT_XOL_TERMS t JOIN dbo.CONTRACT_TREATY_NONPROP l ON l.Id_contract_nonprop=t.ActiveLayerId WHERE l.Id_contract<>t.IdContract OR l.IsActive=0)
 THROW 51004,'Active layer does not belong to its current contract.',1;
IF NOT EXISTS(SELECT 1 FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID('dbo.XOL_INSTALLMENT') AND name='CK_XOL_REMINDER_INTERVAL' AND is_disabled=0 AND is_not_trusted=0)
 THROW 51005,'Reminder interval constraint is missing or not trusted.',1;
SELECT N'PASS' AS XolOperationsReadiness;
