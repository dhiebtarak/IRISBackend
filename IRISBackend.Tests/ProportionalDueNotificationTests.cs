using IRISBackend.Models;
using IRISBackend.Services;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace IRISBackend.Tests;

public sealed partial class OutgoingRemittanceIntegrationTests
{
    private async Task<(int ContractId, PropStatement[] Statements)> DueNotificationSchedule()
    {
        var fo = Prop();
        var request = await PropRequest();
        request.InceptionDate = new(2027, 1, 1);
        request.ExpiryDate = new(2027, 12, 31);
        var created = await fo.Save(null, request, default);
        Assert.True(created.Succeeded, created.Error?.Message);
        var id = created.Value!.ContractId;
        var configured = await fo.SaveFrequency(id, new() { Version = created.Value.Details.Version }, default);
        Assert.True(configured.Succeeded, configured.Error?.Message);
        var rows = await _db.Set<PropStatement>().Where(s => s.Terms.IdContract == id).OrderBy(s => s.Number).ToArrayAsync();
        foreach (var row in rows)
        {
            row.ExpectedStatementDate = new(2029, 1, 1);
            row.ExpectedSettlementDate = new(2029, 2, 1);
        }
        await _db.SaveChangesAsync();
        return (id, rows);
    }

    private Task<List<Notification>> DueAlerts() => _db.Notifications.AsNoTracking()
        .Where(n => n.EntityType == ProportionalStatementDueNotificationService.EntityType)
        .ToListAsync();

    [Fact]
    public async Task ProportionalDueNotificationsCatchUpInUtcForAllEnabledUsersWithoutRepeating()
    {
        var schedule = await DueNotificationSchedule();
        var first = schedule.Statements[0];
        first.ExpectedStatementDate = new(2027, 3, 31);
        first.ExpectedSettlementDate = new(2027, 4, 30);
        void User(string id, bool lockout, DateTimeOffset end) => _db.AspNetUsers.Add(new() {
            Id = id, UserName = id, FullName = id, Department = "Other", Position = "Other",
            LockoutEnabled = lockout, LockoutEnd = end });
        User("disabled-due", true, DateTimeOffset.MaxValue);
        User("locked-due", true, new(2050, 1, 1, 0, 0, 0, TimeSpan.Zero));
        User("expired-lock-due", true, new(2027, 3, 29, 0, 0, 0, TimeSpan.Zero));
        User("lockout-off-due", false, DateTimeOffset.MaxValue);
        await _db.SaveChangesAsync();
        await ProportionalStatementDueNotificationService.Dispatch(_db, new(2027, 3, 30, 23, 59, 59, DateTimeKind.Utc), default);
        Assert.Empty(await DueAlerts());

        var catchUp = new DateTime(2027, 4, 2, 0, 1, 0, DateTimeKind.Utc);
        await ProportionalStatementDueNotificationService.Dispatch(_db, catchUp, default);
        var firstAlerts = await DueAlerts();
        Assert.Equal(4, firstAlerts.Count);
        Assert.Equal(new[] { "back-user", "expired-lock-due", "finance-user", "lockout-off-due" },
            firstAlerts.Select(n => n.RecipientUserId).Order().ToArray());
        Assert.All(firstAlerts, n => {
            Assert.Equal(ProportionalStatementDueNotificationService.ExpectedStatementType, n.NotificationType);
            Assert.Contains("2027-03-31 (UTC)", n.Message);
            Assert.Equal(first.Id, n.EntityId);
            Assert.Equal(catchUp, n.CreatedAt);
            Assert.Null(n.TargetRoute);
        });
        var listed = await Service(_db).GetNotificationsAsync(false, default);
        Assert.True(listed.Succeeded, listed.Error?.Message);
        var own = Assert.Single(listed.Value!, n => n.NotificationType == ProportionalStatementDueNotificationService.ExpectedStatementType);
        Assert.Equal(first.Id, own.EntityId);
        Assert.Null(own.TargetRoute);
        var read = await _db.Notifications.FindAsync(firstAlerts[0].IdNotification);
        read!.IsRead = true;
        await _db.SaveChangesAsync();
        await ProportionalStatementDueNotificationService.Dispatch(_db, catchUp.AddDays(1), default);
        Assert.Equal(4, (await DueAlerts()).Count);

        // Missing the settlement day also catches up, without repeating the first milestone.
        await ProportionalStatementDueNotificationService.Dispatch(_db, new(2027, 5, 1, 0, 0, 0, DateTimeKind.Utc), default);
        var both = await DueAlerts();
        Assert.Equal(8, both.Count);
        Assert.Equal(4, both.Count(n => n.NotificationType == ProportionalStatementDueNotificationService.ExpectedSettlementType));
        var enabledLater = await _db.AspNetUsers.FindAsync("disabled-due");
        enabledLater!.LockoutEnd = null;
        await _db.SaveChangesAsync();
        await ProportionalStatementDueNotificationService.Dispatch(_db, new(2027, 5, 2, 0, 0, 0, DateTimeKind.Utc), default);
        Assert.Equal(10, (await DueAlerts()).Count);
        Assert.Equal(2, (await DueAlerts()).Count(n => n.RecipientUserId == "disabled-due"));
        Assert.Null(first.LastReminderAt);
        Assert.Equal("NotReceived", first.Status);
    }

    [Fact]
    public async Task ProportionalDueNotificationsSendBothCoincidentMilestonesOnceAcrossWorkersAndRestarts()
    {
        var schedule = await DueNotificationSchedule();
        var first = schedule.Statements[0];
        first.ExpectedStatementDate = first.ExpectedSettlementDate = new(2027, 4, 1);
        await _db.SaveChangesAsync();
        var today = new DateTime(2027, 4, 1, 0, 0, 0, DateTimeKind.Utc);
        await using (var worker1 = Context())
        await using (var worker2 = Context())
            await Task.WhenAll(
                ProportionalStatementDueNotificationService.Dispatch(worker1, today, default),
                ProportionalStatementDueNotificationService.Dispatch(worker2, today, default));
        var alerts = await DueAlerts();
        Assert.Equal(4, alerts.Count);
        Assert.All(alerts.GroupBy(n => n.RecipientUserId), group =>
            Assert.Equal(2, group.Select(n => n.NotificationType).Distinct().Count()));
        await using (var restart = Context())
            await ProportionalStatementDueNotificationService.Dispatch(restart, today.AddDays(2), default);
        Assert.Equal(4, (await DueAlerts()).Count);
    }

    [Fact]
    public async Task ProportionalDueNotificationsExcludeReceivedStatementsAndInactiveContractsButIncludeUnreceivedDrafts()
    {
        var schedule = await DueNotificationSchedule();
        foreach (var row in schedule.Statements)
            row.ExpectedStatementDate = row.ExpectedSettlementDate = new(2027, 4, 1);
        schedule.Statements[0].ReceivingDate = new(2027, 3, 31);
        schedule.Statements[1].Status = "Submitted";
        schedule.Statements[2].Status = "Closed";
        schedule.Statements[3].Status = "Draft";
        schedule.Statements[3].DraftReceivingDate = new(2027, 3, 31);
        foreach (var status in new[] { "Cancelled", "Expired", "Historical" })
        {
            var inactive = await DueNotificationSchedule();
            inactive.Statements[0].ExpectedStatementDate = inactive.Statements[0].ExpectedSettlementDate = new(2027, 4, 1);
            var contract = await _db.Contracts.FindAsync(inactive.ContractId);
            if (status == "Historical") contract!.IsCurrent = false;
            else contract!.Status = status;
        }
        await _db.SaveChangesAsync();
        await ProportionalStatementDueNotificationService.Dispatch(_db, new(2027, 4, 1, 12, 0, 0, DateTimeKind.Utc), default);
        var alerts = await DueAlerts();
        Assert.Equal(4, alerts.Count);
        Assert.All(alerts, n => Assert.Equal(schedule.Statements[3].Id, n.EntityId));
    }
}
