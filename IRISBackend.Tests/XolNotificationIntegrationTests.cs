using IRISBackend.Models;
using Xunit;

namespace IRISBackend.Tests;

public sealed partial class OutgoingRemittanceIntegrationTests
{
    [Fact]
    public async Task XolNotificationsKeepSpecializedRoutesAfterReadProjection()
    {
        var created = await Xol().SaveAsync(null, await XolRequest(), default);
        Assert.True(created.Succeeded, created.Error?.Message);
        var id = created.Value!.ContractId;
        foreach (var role in new[] { "Front Officer", "Back Officer" })
            _db.Notifications.Add(new Notification {
                RecipientUserId = "back-user", RecipientRole = role,
                NotificationType = "XolContractBound", Title = "XOL bound", Message = "XOL",
                EntityType = "CONTRACT", EntityId = id, CreatedAt = DateTime.UtcNow,
                TargetRoute = "/old-route-should-be-replaced"
            });
        _db.Notifications.Add(new Notification {
            RecipientUserId = "back-user", RecipientRole = "Back Officer",
            NotificationType = "ContractReadyForDebitNote", Title = "Facultative bound", Message = "Facultative",
            EntityType = "CONTRACT", EntityId = _invoice.IdContract, CreatedAt = DateTime.UtcNow
        });
        await _db.SaveChangesAsync();
        var result = await Service(_db).GetNotificationsAsync(false, default);
        Assert.True(result.Succeeded, result.Error?.Message);
        foreach (var notification in result.Value!.Where(n => n.EntityId == id))
        {
            var workspace = notification.RecipientRole == "Front Officer" ? "front-officer" : "back-officer";
            Assert.Equal($"/workspace/reassurance/{workspace}/contracts/xol/{id}", notification.TargetRoute);
            Assert.Equal(id, notification.ContractId);
        }
        Assert.Equal(2, result.Value!.Count(n => n.EntityId == id));
        var facultative = Assert.Single(result.Value!, n => n.EntityId == _invoice.IdContract);
        Assert.Equal($"/workspace/reassurance/back-officer/contracts/{_invoice.IdContract}/overview", facultative.TargetRoute);
    }
}
