using IRISBackend.Models;
using Microsoft.EntityFrameworkCore;

namespace IRISBackend.Services;

/// <summary>Sends each due-date alert once per unreceived statement and enabled user, with UTC catch-up.</summary>
public sealed class ProportionalStatementDueNotificationService(
    IServiceScopeFactory scopes, ILogger<ProportionalStatementDueNotificationService> logger) : BackgroundService
{
    public const string ExpectedStatementType = "ProportionalExpectedStatementDue";
    public const string ExpectedSettlementType = "ProportionalExpectedSettlementDue";
    // These alerts go to every enabled account, including users without contract-read access.
    public const string EntityType = "PROP_STATEMENT_DUE";

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromHours(1));
        do
        {
            try
            {
                using var scope = scopes.CreateScope();
                await Dispatch(scope.ServiceProvider.GetRequiredService<IRISBackendContext>(),
                    DateTime.UtcNow, stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested) { return; }
            catch (Exception error)
            {
                logger.LogError(error, "Proportional statement due-date notification scan failed.");
            }
        } while (await timer.WaitForNextTickAsync(stoppingToken));
    }

    public static async Task Dispatch(IRISBackendContext db, DateTime utcNow, CancellationToken ct)
    {
        var today = DateOnly.FromDateTime(utcNow);
        var now = new DateTimeOffset(DateTime.SpecifyKind(utcNow, DateTimeKind.Utc));
        await using var transaction = await db.Database.BeginTransactionAsync(
            System.Data.IsolationLevel.Serializable, ct);
        // Serialize workers before reading the notification ledger, including across server instances.
        await db.Database.ExecuteSqlRawAsync("""
            DECLARE @result int;
            EXEC @result = sys.sp_getapplock @Resource = N'IRIS:ProportionalStatementDueNotifications',
                @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 10000;
            IF @result < 0 THROW 51000, 'Unable to acquire the statement due notification lock.', 1;
            """, ct);
        var pending = await db.Set<PropStatement>().AsNoTracking()
            .Include(s => s.Terms).ThenInclude(t => t.IdContractNavigation)
            .Where(s => (s.Status == "NotReceived" || s.Status == "Draft") && s.ReceivingDate == null &&
                s.Terms.IdContractNavigation.IsCurrent &&
                s.Terms.IdContractNavigation.Status != "Cancelled" &&
                s.Terms.IdContractNavigation.Status != "Expired" &&
                (s.ExpectedStatementDate <= today || s.ExpectedSettlementDate <= today))
            .ToListAsync(ct);
        var recipients = await db.AspNetUsers.AsNoTracking()
            .Where(u => !u.LockoutEnabled || u.LockoutEnd == null || u.LockoutEnd <= now)
            .Select(u => u.Id).ToArrayAsync(ct);
        var ids = pending.Select(s => s.Id).ToArray();
        var sent = await db.Notifications.AsNoTracking()
            .Where(n => n.EntityType == EntityType && n.EntityId != null && ids.Contains(n.EntityId.Value) &&
                (n.NotificationType == ExpectedStatementType || n.NotificationType == ExpectedSettlementType))
            .Select(n => new { StatementId = n.EntityId!.Value, n.NotificationType, n.RecipientUserId })
            .ToListAsync(ct);
        var delivered = sent.Select(n => (n.StatementId, n.NotificationType, n.RecipientUserId)).ToHashSet();
        foreach (var statement in pending)
        {
            var contract = statement.Terms.IdContractNavigation;
            Send(ExpectedStatementType, "Expected statement date reached", statement.ExpectedStatementDate);
            Send(ExpectedSettlementType, "Expected settlement date reached", statement.ExpectedSettlementDate);

            void Send(string type, string title, DateOnly due)
            {
                if (due == default || due > today) return;
                foreach (var recipient in recipients)
                {
                    if (!delivered.Add((statement.Id, type, recipient))) continue;
                    db.Notifications.Add(new()
                    {
                        RecipientUserId = recipient, NotificationType = type, Title = title,
                        Message = $"{contract.Umr ?? contract.Name}: statement {statement.Number} has not been received. {title}: {due:yyyy-MM-dd} (UTC).",
                        EntityType = EntityType, EntityId = statement.Id,
                        CreatedAt = utcNow, CreatedBy = nameof(ProportionalStatementDueNotificationService)
                    });
                }
            }
        }
        await db.SaveChangesAsync(ct);
        await transaction.CommitAsync(ct);
    }
}
