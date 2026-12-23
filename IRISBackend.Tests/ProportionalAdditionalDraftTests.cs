using IRISBackend.DTOs;
using IRISBackend.Models;
using IRISBackend.Services;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace IRISBackend.Tests;

public sealed partial class OutgoingRemittanceIntegrationTests
{
    private async Task<PropContractResponse> ContractForUnsavedAdditional(string kind = "Surplus")
    {
        var fo = Prop();
        var created = await fo.Save(null, await PropRequest(kind), default);
        Assert.True(created.Succeeded, created.Error?.Message);
        var configured = await fo.SaveFrequency(created.Value!.ContractId, new() { Version = created.Value.Details.Version }, default);
        Assert.True(configured.Succeeded, configured.Error?.Message);
        return configured.Value!;
    }

    [Theory]
    [InlineData("Surplus", "1(a)")]
    [InlineData("QuotaShare", "1(a)")]
    public async Task ProportionalAdditionalPreviewAndCalculationDoNotPersistRowsOrChangeVersion(string kind, string label)
    {
        var contract = await ContractForUnsavedAdditional(kind);
        var id = contract.ContractId;
        var source = contract.Statements[0];
        var bo = Prop("Back Officer");
        var pending = await bo.PrepareAdditionalStatement(id, source.Id, default);
        Assert.True(pending.Succeeded, pending.Error?.Message);
        Assert.Equal(0, pending.Value!.Id);
        Assert.Equal(5, pending.Value.Number);
        Assert.Equal(label, pending.Value.DisplayNumber);
        Assert.Equal(source.Id, pending.Value.Input!.AdditionalToStatementId);
        Assert.False(pending.Value.CanDelete);
        Assert.True(pending.Value.CanEdit);
        var calculated = await bo.CalculateAdditionalStatement(id, source.Id,
            new() { Version = contract.Details.Version, SaveDraft = true, Entries = new() { ["Premium"] = 100 } }, default);
        Assert.True(calculated.Succeeded, calculated.Error?.Message);
        Assert.Equal(100m, calculated.Value!.Entries["Premium"]);
        Assert.Equal(4, await _db.Set<PropStatement>().CountAsync());
        Assert.Equal(0, await _db.Set<PropStatementEntry>().CountAsync());
        Assert.Equal(0, await _db.Set<PropRetainedReserve>().CountAsync());
        Assert.Equal(0, await _db.Set<PropDeficit>().CountAsync());
        var reopened = await bo.Get(id, default);
        Assert.Equal(contract.Details.Version, reopened.Value!.Details.Version);
        Assert.Equal(4, reopened.Value.Statements.Count);
        var again = await bo.PrepareAdditionalStatement(id, source.Id, default);
        Assert.Equal(5, again.Value!.Number);
        Assert.Equal(403, (await Prop().PrepareAdditionalStatement(id, source.Id, default)).StatusCode);
        Assert.Equal(403, (await Prop().CalculateAdditionalStatement(id, source.Id, new(), default)).StatusCode);
        var other = await Prop().Save(null, await PropRequest(kind), default);
        Assert.Equal(404, (await bo.PrepareAdditionalStatement(other.Value!.ContractId, source.Id, default)).StatusCode);
    }

    [Theory]
    [InlineData("Surplus", true)]
    [InlineData("Surplus", false)]
    [InlineData("QuotaShare", true)]
    public async Task ProportionalAdditionalSaveCreatesExactlyOneStatementAndUsesOneVersionChange(string kind, bool draft)
    {
        var contract = await ContractForUnsavedAdditional(kind);
        var id = contract.ContractId;
        var source = contract.Statements[0];
        var bo = Prop("Back Officer");
        var configured = await Prop().SaveReserves(id, new() { Version = contract.Details.Version,
            Reserves = [new() { Kind = "Premium", RatePct = 10 }, new() { Kind = "Claim", RatePct = 0 }] }, default);
        Assert.True(configured.Succeeded, configured.Error?.Message);
        var version = configured.Value!.Details.Version;
        var pending = await bo.PrepareAdditionalStatement(id, source.Id, default);
        Assert.True(pending.Succeeded);
        var saved = await bo.SaveAdditionalStatement(id, source.Id, new() {
            Version = version, SaveDraft = draft, ReceivingDate = draft ? null : source.PeriodEnd,
            Entries = new() { ["Premium"] = 100 } }, default);
        Assert.True(saved.Succeeded, saved.Error?.Message);
        Assert.Equal(version + 1, saved.Value!.Details.Version);
        Assert.Equal(5, saved.Value.Statements.Count);
        var added = saved.Value.Statements.Single(s => s.Number == 5);
        Assert.True(added.Id > 0);
        Assert.Equal(draft ? "Draft" : "Submitted", added.Status);
        Assert.Equal(source.Id, added.Input!.AdditionalToStatementId);
        Assert.Equal(source.PeriodStart, added.PeriodStart);
        Assert.Equal(source.PeriodEnd, added.PeriodEnd);
        Assert.Equal(100m, added.Input.Entries["Premium"]);
        if (!draft)
        {
            var reserve = await _db.Set<PropRetainedReserve>().SingleAsync(r => r.StatementId == added.Id);
            Assert.Equal(10m, reserve.OriginalAmount);
        }
        var duplicate = await bo.SaveAdditionalStatement(id, source.Id, new() {
            Version = version, SaveDraft = true, Entries = new() { ["Premium"] = 200 } }, default);
        Assert.Equal(409, duplicate.StatusCode);
        Assert.Equal(5, await _db.Set<PropStatement>().CountAsync());
        var edited = await bo.SaveStatement(id, added.Id, new() {
            Version = saved.Value.Details.Version, SaveDraft = draft,
            ReceivingDate = draft ? null : source.PeriodEnd, Entries = new() { ["Premium"] = 150 } }, default);
        Assert.True(edited.Succeeded, edited.Error?.Message);
        Assert.Equal(5, edited.Value!.Statements.Count);
        Assert.Equal(150m, edited.Value.Statements.Single(s => s.Id == added.Id).Input!.Entries["Premium"]);
    }

    [Fact]
    public async Task ProportionalAdditionalSaveFailureRollsBackCreationAndDoesNotConsumeStatementNumber()
    {
        var contract = await ContractForUnsavedAdditional();
        var id = contract.ContractId;
        var source = contract.Statements[0];
        var bo = Prop("Back Officer");
        var invalid = await bo.SaveAdditionalStatement(id, source.Id, new() {
            Version = contract.Details.Version, SaveDraft = false, Entries = new() { ["Premium"] = 100 } }, default);
        Assert.Equal(400, invalid.StatusCode);
        _db.ChangeTracker.Clear();
        Assert.Equal(4, await _db.Set<PropStatement>().CountAsync());
        var ledgerFailure = await bo.SaveAdditionalStatement(id, source.Id, new() {
            Version = contract.Details.Version, SaveDraft = false, ReceivingDate = source.PeriodEnd,
            Entries = new() { ["Premium"] = 100, ["PremiumReserveReleased"] = 1000 },
            ManualOverrides = ["PremiumReserveReleased"] }, default);
        Assert.Equal(400, ledgerFailure.StatusCode);
        _db.ChangeTracker.Clear();
        Assert.Equal(4, await _db.Set<PropStatement>().CountAsync());
        Assert.Equal(0, await _db.Set<PropStatementEntry>().CountAsync());
        Assert.Equal(0, await _db.Set<PropReserveRelease>().CountAsync());
        var reopened = await bo.Get(id, default);
        Assert.Equal(contract.Details.Version, reopened.Value!.Details.Version);
        var next = await bo.PrepareAdditionalStatement(id, source.Id, default);
        Assert.Equal(5, next.Value!.Number);
        var valid = await bo.SaveAdditionalStatement(id, source.Id, new() {
            Version = contract.Details.Version, SaveDraft = true, Entries = new() { ["Premium"] = 100 } }, default);
        Assert.True(valid.Succeeded, valid.Error?.Message);
        Assert.Single(valid.Value!.Statements, s => s.Number == 5);
        Assert.Equal(5, await _db.Set<PropStatement>().CountAsync());
    }

    [Fact]
    public async Task ProportionalUnsavedCorrectionPreservesItsSourceAndCarriesServerDerivedCorrectionMetadata()
    {
        var contract = await ContractForUnsavedAdditional();
        var source = contract.Statements[0];
        var stored = await _db.Set<PropStatement>().FindAsync(source.Id);
        stored!.Status = "Closed";
        stored.Balance = 100;
        await _db.SaveChangesAsync();
        var bo = Prop("Back Officer");
        var preview = await bo.PrepareAdditionalStatement(contract.ContractId, source.Id, default);
        Assert.True(preview.Succeeded, preview.Error?.Message);
        Assert.Equal(source.Id, preview.Value!.Input!.CorrectionOfStatementId);
        Assert.Equal(0m, preview.Value.Input.Entries["PremiumReserveRetained"]);
        Assert.Equal(4, await _db.Set<PropStatement>().CountAsync());
        var saved = await bo.SaveAdditionalStatement(contract.ContractId, source.Id, new() {
            Version = contract.Details.Version, SaveDraft = true, Entries = new() { ["Premium"] = 50 } }, default);
        Assert.True(saved.Succeeded, saved.Error?.Message);
        var added = saved.Value!.Statements.Single(s => s.Number == 5);
        Assert.Equal(source.Id, added.CorrectionOfStatementId);
        Assert.Equal(100m, saved.Value.Statements.Single(s => s.Id == source.Id).Balance);
        Assert.Equal("Closed", saved.Value.Statements.Single(s => s.Id == source.Id).Status);
    }
}
