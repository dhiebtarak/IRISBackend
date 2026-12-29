using IRISBackend.DTOs;
using IRISBackend.Models;
using Microsoft.EntityFrameworkCore;
using Xunit;
namespace IRISBackend.Tests;
public sealed partial class OutgoingRemittanceIntegrationTests
{
    [Fact]
    public async Task XolAdjustmentsEnforcePermissionsAndPersistPositiveAndZeroHistoryWithoutFinancialSideEffects()
    {
        var service = Xol(); var input = await XolRequest(); input.Layers[0].Loading = "80/100";
        var created = await service.SaveAsync(null, input, default); Assert.True(created.Succeeded, created.Error?.Message);
        var c = created.Value!; var id = c.ContractId; var layerId = c.Layers[0].Id;
        Assert.False(c.CanApplyAdjustment);
        Assert.Equal(409, (await service.ApplyAdjustmentAsync(id, layerId, new(c.Details.Version, 2150000m), default)).StatusCode);
        var entity = await _db.Contracts.FindAsync(id); entity!.Status = "Bound"; await _db.SaveChangesAsync();
        var installmentBefore = await _db.Set<XolInstallment>().Where(i => i.LayerId == layerId).Select(i => new { i.Id, i.Amount, i.SettlementDate }).ToListAsync();
        var invoices = await _db.Invoices.CountAsync(); var notifications = await _db.Notifications.CountAsync(); var gross = entity.GrossPremium;
        Assert.Equal(403, (await Xol("Front Officer", "finance-user").ApplyAdjustmentAsync(id, layerId, new(c.Details.Version, 2150000m), default)).StatusCode);
        Assert.Equal(403, (await Xol("Finance Officer").ApplyAdjustmentAsync(id, layerId, new(c.Details.Version, 2150000m), default)).StatusCode);
        foreach (var invalid in new decimal?[] { null, -1m, 1.00001m, 100000000000000m })
            Assert.Equal(400, (await service.ApplyAdjustmentAsync(id, layerId, new(c.Details.Version, invalid), default)).StatusCode);
        var positive = await Xol("Back Officer", "finance-user").ApplyAdjustmentAsync(id, layerId, new(c.Details.Version, 2150000m), default);
        Assert.True(positive.Succeeded, positive.Error?.Message); Assert.True(positive.Value!.CanApplyAdjustment);
        var saved = Assert.Single(positive.Value.Layers[0].Adjustments!);
        Assert.Equal(17090m, saved.AdditionalPremium); Assert.Equal(113090m, saved.GrossAdjustedPremium); Assert.Equal("80/100", saved.Loading);
        Assert.Equal(2000000m, saved.Epi); Assert.Equal(96000m, saved.Mdp); Assert.Equal(DateTimeKind.Utc, saved.CreatedAt.Kind);
        Assert.Equal("finance-user", (await _db.Set<XolLayerAdjustment>().SingleAsync(a => a.Id == saved.Id)).CreatedBy);
        Assert.Equal(409, (await service.ApplyAdjustmentAsync(id, layerId, new(c.Details.Version, 2150000m), default)).StatusCode);
        var zero = await service.ApplyAdjustmentAsync(id, layerId, new(positive.Value.Details.Version, 1000000m), default);
        Assert.True(zero.Succeeded, zero.Error?.Message); Assert.True(zero.Value!.CanApplyAdjustment);
        Assert.Equal(2, zero.Value.Layers[0].Adjustments!.Count); Assert.Equal(0m, zero.Value.Layers[0].Adjustments![0].AdditionalPremium);
        var other = await service.SaveAsync(null, await XolRequest(), default); Assert.True(other.Succeeded);
        Assert.Equal(404, (await service.ApplyAdjustmentAsync(id, other.Value!.Layers[0].Id, new(zero.Value.Details.Version, 1m), default)).StatusCode);
        Assert.Equal(installmentBefore, await _db.Set<XolInstallment>().Where(i => i.LayerId == layerId).Select(i => new { i.Id, i.Amount, i.SettlementDate }).ToListAsync());
        Assert.Equal(invoices, await _db.Invoices.CountAsync()); Assert.Equal(notifications, await _db.Notifications.CountAsync()); Assert.Equal(gross, entity.GrossPremium);
        var layer = await _db.ContractTreatyNonprops.FindAsync(layerId); layer!.Mdp = 100000m; layer.Loading = "90/100"; await _db.SaveChangesAsync();
        _db.ChangeTracker.Clear();
        var reopened = (await service.GetAsync(id, default)).Value!;
        var original = reopened.Layers[0].Adjustments!.Single(a => a.Id == saved.Id);
        Assert.Equal(96000m, original.Mdp); Assert.Equal("80/100", original.Loading); Assert.Equal(17090m, original.AdditionalPremium);
        Assert.Equal(2, reopened.Layers[0].Adjustments!.Count);
    }

    [Fact]
    public async Task XolAdjustmentDeploymentUpgradesAndRepeatsWithoutChangingExistingFinancialData()
    {
        var created = await Xol().SaveAsync(null, await XolRequest(), default); Assert.True(created.Succeeded);
        var before = await _db.Set<XolInstallment>().Select(i => new { i.Id, i.Amount, i.SettlementDate }).ToListAsync();
        var invoices = await _db.Invoices.Select(i => new { i.IdInvoice, i.GrossPremium }).ToListAsync();
        await _db.Database.ExecuteSqlRawAsync("DROP TABLE dbo.XOL_LAYER_ADJUSTMENT;");
        var sql = await File.ReadAllTextAsync(XolSqlFile("20261222_xol_year_end_adjustments.sql"));
        await _db.Database.ExecuteSqlRawAsync(sql); await _db.Database.ExecuteSqlRawAsync(sql);
        Assert.Equal(before, await _db.Set<XolInstallment>().Select(i => new { i.Id, i.Amount, i.SettlementDate }).ToListAsync());
        Assert.Equal(invoices, await _db.Invoices.Select(i => new { i.IdInvoice, i.GrossPremium }).ToListAsync());
        Assert.Empty(await _db.Set<XolLayerAdjustment>().ToListAsync());
        var c = created.Value!; var entity = await _db.Contracts.FindAsync(c.ContractId); entity!.Status = "Bound"; await _db.SaveChangesAsync();
        Assert.True((await Xol().ApplyAdjustmentAsync(c.ContractId, c.Layers[0].Id, new(c.Details.Version, 2150000m), default)).Succeeded);
    }
}
