-- SCRUM-144. Apply phase1, then 20261222_xol_layer_activation.sql, then this script before application rollout.
-- No historical reminders are invented. NULL LastReminderAt means not yet started (first reminder manual).
SET XACT_ABORT ON;
BEGIN TRY
 BEGIN TRAN;
 DECLARE @r int;EXEC @r=sys.sp_getapplock @Resource=N'IRIS_XOL_20261222_reminders',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=15000;
 IF @r<0 THROW 51000,'Could not acquire deployment lock.',1;
 IF COL_LENGTH('dbo.CONTRACT_XOL_TERMS','ActiveLayerId') IS NULL THROW 51001,'Apply XOL layer activation first.',1;
 IF COL_LENGTH('dbo.XOL_INSTALLMENT','LastReminderAt') IS NULL ALTER TABLE dbo.XOL_INSTALLMENT ADD LastReminderAt datetime2 NULL;
 IF COL_LENGTH('dbo.XOL_INSTALLMENT','ReminderIntervalDays') IS NULL ALTER TABLE dbo.XOL_INSTALLMENT ADD ReminderIntervalDays int NOT NULL CONSTRAINT DF_XOL_REMINDER_INTERVAL DEFAULT(15) WITH VALUES;
 IF NOT EXISTS(SELECT 1 FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID('dbo.XOL_INSTALLMENT') AND name='CK_XOL_REMINDER_INTERVAL')
 EXEC(N'ALTER TABLE dbo.XOL_INSTALLMENT WITH CHECK ADD CONSTRAINT CK_XOL_REMINDER_INTERVAL CHECK(ReminderIntervalDays BETWEEN 1 AND 365)');
 IF NOT EXISTS(SELECT 1 FROM sys.indexes WHERE object_id=OBJECT_ID('dbo.XOL_INSTALLMENT') AND name='IX_XOL_INSTALLMENT_REMINDERS')
 EXEC(N'CREATE INDEX IX_XOL_INSTALLMENT_REMINDERS ON dbo.XOL_INSTALLMENT(SettlementDate,LastReminderAt) INCLUDE(LayerId,ReminderIntervalDays)');
 COMMIT;
END TRY
BEGIN CATCH
 IF XACT_STATE()<>0 ROLLBACK;
 THROW;
END CATCH;
-- Uses existing NOTIFICATION table; NotificationType=XolInstallmentReminder, EntityType=XOL_INSTALLMENT.
-- Rollback application with additive columns/history retained; stop worker before rolling application back.
