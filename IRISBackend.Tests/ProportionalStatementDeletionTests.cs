using IRISBackend.DTOs;
using IRISBackend.Models;
using IRISBackend.Services;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace IRISBackend.Tests;

public sealed class ProportionalStatementDeletionTests
{
    private static (Contract Contract, PropStatement Original, PropStatement Child) Draft()
    {
        var contract = new Contract { TypeOfBusiness = ContractTypeNames.TreatyProportionalSurplus, ContractTreatyProp = new() };
        var original = new PropStatement { Id = 1, Number = 1, PeriodStart = new(2027, 1, 1), PeriodEnd = new(2027, 3, 31) };
        var child = new PropStatement { Id = 5, Number = 5, Status = "Draft", PeriodStart = original.PeriodStart, PeriodEnd = original.PeriodEnd };
        contract.ContractTreatyProp.Statements.Add(original);
        contract.ContractTreatyProp.Statements.Add(child);
        return (contract, original, child);
    }

    [Theory]
    [InlineData("Draft", true)]
    [InlineData("NotReceived", true)]
    [InlineData("Submitted", true)]
    [InlineData("Closed", false)]
    public void DraftAndUnclosedSubmittedAdditionsAreDeletable(string status, bool allowed)
    {
        var data = Draft();
        data.Child.Status = status;
        Assert.Equal(allowed, ProportionalStatementDeletion.BlockReason(data.Contract, data.Child) is null);
        Assert.NotNull(ProportionalStatementDeletion.BlockReason(data.Contract, data.Original));
    }

    [Theory]
    [InlineData("retention")]
    [InlineData("release")]
    [InlineData("closing")]
    [InlineData("deficit")]
    [InlineData("deficit-use")]
    [InlineData("receiving")]
    [InlineData("settled")]
    public void FinancialRecordsOrReceiptPreventDeletingEvenAnInconsistentDraft(string record)
    {
        var data = Draft();
        switch (record)
        {
            case "retention": data.Child.Retentions.Add(new()); break;
            case "release": data.Child.Releases.Add(new()); break;
            case "closing": data.Child.ReinsurerClosings.Add(new()); break;
            case "deficit": data.Contract.ContractTreatyProp.Deficits.Add(new() { OriginStatementId = data.Child.Id }); break;
            case "deficit-use":
                var deficit = new PropDeficit();
                deficit.Uses.Add(new() { StatementId = data.Child.Id });
                data.Contract.ContractTreatyProp.Deficits.Add(deficit);
                break;
            case "receiving": data.Child.ReceivingDate = new(2027, 4, 1); break;
            case "settled": data.Child.SettledDate = new(2027, 4, 1); break;
        }
        Assert.NotNull(ProportionalStatementDeletion.BlockReason(data.Contract, data.Child));
    }

    [Fact]
    public void QuotaShareDoesNotGainStatementDeletion()
    {
        var data = Draft();
        data.Contract.TypeOfBusiness = ContractTypeNames.TreatyProportionalQuotaShare;
        Assert.NotNull(ProportionalStatementDeletion.BlockReason(data.Contract, data.Child));
    }
    [Theory]
    [InlineData("closing")]
    [InlineData("settled")]
    [InlineData("reserve-used")]
    [InlineData("deficit-used")]
    [InlineData("later-submitted")]
    [InlineData("correction")]
    public void SubmittedDeletionPreservesClosingAndDownstreamFinancialDependencies(string dependency)
    {
        var data = Draft();
        data.Child.Status = "Submitted";
        data.Child.ReceivingDate = new(2027, 4, 1);
        switch (dependency)
        {
            case "closing": data.Child.ReinsurerClosings.Add(new()); break;
            case "settled": data.Child.SettledDate = new(2027, 4, 2); break;
            case "reserve-used":
                var reserve = new PropRetainedReserve();
                reserve.Releases.Add(new());
                data.Child.Retentions.Add(reserve);
                break;
            case "deficit-used":
                var deficit = new PropDeficit { OriginStatementId = data.Child.Id };
                deficit.Uses.Add(new());
                data.Contract.ContractTreatyProp.Deficits.Add(deficit);
                break;
            case "later-submitted":
                data.Contract.ContractTreatyProp.Statements.Add(new() { Id = 6, Number = 6, Status = "Submitted",
                    PeriodStart = data.Child.PeriodStart, PeriodEnd = data.Child.PeriodEnd });
                break;
            case "correction":
                data.Contract.ContractTreatyProp.Statements.Add(new() { Id = 6, Number = 6, Status = "Draft",
                    CalculationInputs = System.Text.Json.JsonSerializer.Serialize(new PropStatementRequest { CorrectionOfStatementId = data.Child.Id }) });
                break;
        }
        Assert.NotNull(ProportionalStatementDeletion.BlockReason(data.Contract, data.Child));
    }

}

public sealed partial class OutgoingRemittanceIntegrationTests
{
    private async Task<(PropContractResponse Contract, PropStatementDto Child)> AdditionalDraftForDeletion()
    {
        var fo = Prop();
        var created = await fo.Save(null, await PropRequest("Surplus"), default);
        Assert.True(created.Succeeded, created.Error?.Message);
        var configured = await fo.SaveFrequency(created.Value!.ContractId, new() { Version = created.Value.Details.Version }, default);
        Assert.True(configured.Succeeded, configured.Error?.Message);
        var added = await Prop("Back Officer").AddStatement(created.Value.ContractId,
            configured.Value!.Statements[0].Id, new() { Version = configured.Value.Details.Version }, default);
        Assert.True(added.Succeeded, added.Error?.Message);
        return (added.Value!, added.Value!.Statements.Single(s => s.Number == 5));
    }

    [Fact]
    public async Task ProportionalDraftDeletionIsScopedVersionedAndRemovesOnlyTheDraftAndItsNotifications()
    {
        var data = await AdditionalDraftForDeletion();
        var id = data.Contract.ContractId;
        var child = data.Child;
        var original = data.Contract.Statements[0];
        Assert.True(child.CanDelete);
        Assert.False(original.CanDelete);
        var bo = Prop("Back Officer");
        var saved = await bo.SaveStatement(id, child.Id, new() {
            Version = data.Contract.Details.Version, SaveDraft = true,
            Entries = new() { ["Premium"] = 123.456m } }, default);
        Assert.True(saved.Succeeded, saved.Error?.Message);
        var version = saved.Value!.Details.Version;
        Assert.True(await _db.Set<PropStatementEntry>().AnyAsync(e => e.StatementId == child.Id));
        _db.Notifications.AddRange(
            new() { RecipientUserId = "back-user", NotificationType = "ProportionalExpectedStatementDue", EntityType = "PROP_STATEMENT_DUE", EntityId = child.Id, Title = "Due", Message = "Due" },
            new() { RecipientUserId = "back-user", NotificationType = "ProportionalClosingReminder", EntityType = "PROP_STATEMENT", EntityId = child.Id, Title = "Reminder", Message = "Reminder" },
            new() { RecipientUserId = "back-user", NotificationType = "Unrelated", EntityType = "INVOICE", EntityId = child.Id, Title = "Invoice", Message = "Unrelated" });
        await _db.SaveChangesAsync();
        Assert.Equal(409, (await bo.DeleteStatement(id, child.Id, new() { Version = data.Contract.Details.Version }, default)).StatusCode);
        Assert.Equal(403, (await Prop("Front Officer").DeleteStatement(id, child.Id, new() { Version = version }, default)).StatusCode);
        var other = await Prop().Save(null, await PropRequest("Surplus"), default);
        Assert.Equal(404, (await bo.DeleteStatement(other.Value!.ContractId, child.Id, new() { Version = other.Value.Details.Version }, default)).StatusCode);
        Assert.Equal(409, (await bo.DeleteStatement(id, original.Id, new() { Version = version }, default)).StatusCode);
        var deleted = await bo.DeleteStatement(id, child.Id, new() { Version = version }, default);
        Assert.True(deleted.Succeeded, deleted.Error?.Message);
        Assert.Equal(version + 1, deleted.Value!.Details.Version);
        Assert.Equal(4, deleted.Value.Statements.Count);
        Assert.Contains(deleted.Value.Statements, s => s.Id == original.Id && s.Number == original.Number);
        Assert.False(await _db.Set<PropStatement>().AnyAsync(s => s.Id == child.Id));
        Assert.False(await _db.Set<PropStatementEntry>().AnyAsync(e => e.StatementId == child.Id));
        Assert.False(await _db.Notifications.AnyAsync(n => n.EntityId == child.Id && (n.EntityType == "PROP_STATEMENT" || n.EntityType == "PROP_STATEMENT_DUE")));
        Assert.True(await _db.Notifications.AnyAsync(n => n.EntityId == child.Id && n.EntityType == "INVOICE"));
        Assert.Equal(404, (await bo.ExportStatement(id, child.Id, default)).StatusCode);
        var reopened = await bo.Get(id, default);
        Assert.Equal(4, reopened.Value!.Statements.Count);
        var again = await bo.AddStatement(id, original.Id, new() { Version = reopened.Value.Details.Version }, default);
        Assert.True(again.Succeeded, again.Error?.Message);
        var replacement = again.Value!.Statements.Single(s => s.Number == 5);
        Assert.NotEqual(child.Id, replacement.Id);
        Assert.Equal("1(a)", replacement.DisplayNumber);
    }


    [Fact]
    public async Task ProportionalDraftDeletionKeepsDependentDraftsAndRelinksThemToThePeriodOriginal()
    {
        var data = await AdditionalDraftForDeletion();
        var bo = Prop("Back Officer");
        var added = await bo.AddStatement(data.Contract.ContractId, data.Child.Id, new() { Version = data.Contract.Details.Version }, default);
        Assert.True(added.Succeeded, added.Error?.Message);
        var leaf = added.Value!.Statements.Single(s => s.Number == 6);
        var parent = added.Value.Statements.Single(s => s.Id == data.Child.Id);
        Assert.True(parent.CanDelete);
        var deletedParent = await bo.DeleteStatement(data.Contract.ContractId, parent.Id, new() { Version = added.Value.Details.Version }, default);
        Assert.True(deletedParent.Succeeded, deletedParent.Error?.Message);
        var remaining = deletedParent.Value!.Statements.Single(s => s.Id == leaf.Id);
        Assert.Equal(data.Contract.Statements[0].Id, remaining.Input!.AdditionalToStatementId);
        Assert.Equal("1(a)", remaining.DisplayNumber);
        Assert.True(remaining.CanDelete);
        var deletedLeaf = await bo.DeleteStatement(data.Contract.ContractId, remaining.Id, new() { Version = deletedParent.Value.Details.Version }, default);
        Assert.True(deletedLeaf.Succeeded, deletedLeaf.Error?.Message);
        Assert.Equal(4, deletedLeaf.Value!.Statements.Count);
    }

    [Fact]
    public async Task ProportionalSubmittedAdditionalStatementsCanBeDeletedBeforeClosing()
    {
        var data = await AdditionalDraftForDeletion();
        var bo = Prop("Back Officer");
        var submitted = await bo.SaveStatement(data.Contract.ContractId, data.Child.Id, new() {
            Version = data.Contract.Details.Version, SaveDraft = false,
            ReceivingDate = data.Child.PeriodEnd, Entries = new() { ["Premium"] = 100 } }, default);
        Assert.True(submitted.Succeeded, submitted.Error?.Message);
        Assert.True(submitted.Value!.Statements.Single(s => s.Id == data.Child.Id).CanDelete);
        var result = await bo.DeleteStatement(data.Contract.ContractId, data.Child.Id, new() { Version = submitted.Value.Details.Version }, default);
        Assert.True(result.Succeeded, result.Error?.Message);
        Assert.False(await _db.Set<PropStatement>().AnyAsync(s => s.Id == data.Child.Id));
    }

    [Fact]
    public async Task ProportionalDeletingFirstDraftRelabelsRemainingAdditionsWithoutChangingTheirIdentityOrAmounts()
    {
        var data = await AdditionalDraftForDeletion();
        var id = data.Contract.ContractId;
        var root = data.Contract.Statements[0];
        var bo = Prop("Back Officer");
        var addedB = await bo.AddStatement(id, root.Id, new() { Version = data.Contract.Details.Version }, default);
        Assert.True(addedB.Succeeded, addedB.Error?.Message);
        var b = addedB.Value!.Statements.Single(s => s.Number == 6);
        var addedC = await bo.AddStatement(id, root.Id, new() { Version = addedB.Value.Details.Version }, default);
        Assert.True(addedC.Succeeded, addedC.Error?.Message);
        var c = addedC.Value!.Statements.Single(s => s.Number == 7);
        var saved = await bo.SaveStatement(id, b.Id, new() { Version = addedC.Value.Details.Version,
            SaveDraft = true, Entries = new() { ["Premium"] = 200 } }, default);
        Assert.True(saved.Succeeded, saved.Error?.Message);
        var before = saved.Value!.Statements.Single(s => s.Id == b.Id);
        Assert.True(saved.Value.Statements.Single(s => s.Id == data.Child.Id).CanDelete);
        var deleted = await bo.DeleteStatement(id, data.Child.Id, new() { Version = saved.Value.Details.Version }, default);
        Assert.True(deleted.Succeeded, deleted.Error?.Message);
        var afterB = deleted.Value!.Statements.Single(s => s.Id == b.Id);
        var afterC = deleted.Value.Statements.Single(s => s.Id == c.Id);
        Assert.Equal("1(a)", afterB.DisplayNumber);
        Assert.Equal("1(b)", afterC.DisplayNumber);
        Assert.Equal(6, afterB.Number);
        Assert.Equal(7, afterC.Number);
        Assert.Equal(before.Balance, afterB.Balance);
        Assert.Equal(before.Input!.Entries["Premium"], afterB.Input!.Entries["Premium"]);
        var reopened = await bo.Get(id, default);
        Assert.Equal("1(a)", reopened.Value!.Statements.Single(s => s.Id == b.Id).DisplayNumber);
        Assert.Equal("1(b)", reopened.Value.Statements.Single(s => s.Id == c.Id).DisplayNumber);
    }

    [Fact]
    public async Task ProportionalDeletingSubmittedAdditionRestoresReserveAndDeficitBalancesAndPreservesLaterDraft()
    {
        var data = await AdditionalDraftForDeletion();
        var id = data.Contract.ContractId;
        var root = data.Contract.Statements[0];
        var configured = await Prop().SaveReserves(id, new() { Version = data.Contract.Details.Version,
            Reserves = [new() { Kind = "Premium", RatePct = 10, InterestPct = 5, TaxPct = 20 },
                        new() { Kind = "Claim", RatePct = 0 }] }, default);
        Assert.True(configured.Succeeded, configured.Error?.Message);
        var bo = Prop("Back Officer");
        var original = await bo.SaveStatement(id, root.Id, new() { Version = configured.Value!.Details.Version,
            SaveDraft = false, ReceivingDate = root.PeriodEnd, Entries = new() { ["Premium"] = 1000 } }, default);
        Assert.True(original.Succeeded, original.Error?.Message);
        var submitted = await bo.SaveStatement(id, data.Child.Id, new() { Version = original.Value!.Details.Version,
            SaveDraft = false, ReceivingDate = data.Child.PeriodEnd, Entries = new() { ["Premium"] = 100 } }, default);
        Assert.True(submitted.Succeeded, submitted.Error?.Message);
        var sourceRetention = await _db.Set<PropRetainedReserve>().SingleAsync(r => r.StatementId == root.Id);
        var retentionId = sourceRetention.Id;
        Assert.Equal(100m, sourceRetention.ReleasedAmount);
        Assert.True(await _db.Set<PropRetainedReserve>().AnyAsync(r => r.StatementId == data.Child.Id));
        var terms = await _db.Set<ContractTreatyProp>().SingleAsync(t => t.IdContract == id);
        var sourceDeficit = new PropDeficit { PropId = terms.IdContractTreatyProp, OriginStatementId = root.Id,
            OriginPeriodStart = root.PeriodStart, OriginPeriodEnd = root.PeriodEnd,
            OriginalAmount = 100, RemainingAmount = 70, ConsumedAmount = 30, Status = "PartiallyUsed",
            IsAt100Percent = true, CreatedAt = DateTime.UtcNow, CreatedBy = "back-user" };
        var createdDeficit = new PropDeficit { PropId = terms.IdContractTreatyProp, OriginStatementId = data.Child.Id,
            OriginPeriodStart = data.Child.PeriodStart, OriginPeriodEnd = data.Child.PeriodEnd,
            OriginalAmount = 80, RemainingAmount = 80, IsAt100Percent = true,
            CreatedAt = DateTime.UtcNow, CreatedBy = "back-user" };
        _db.AddRange(sourceDeficit, createdDeficit);
        await _db.SaveChangesAsync();
        _db.Set<PropDeficitUse>().Add(new() { DeficitId = sourceDeficit.Id, StatementId = data.Child.Id,
            Amount = 30, CreatedAt = DateTime.UtcNow, CreatedBy = "back-user" });
        await _db.SaveChangesAsync();
        var sourceDeficitId = sourceDeficit.Id;
        var addedDraft = await bo.AddStatement(id, data.Child.Id, new() { Version = submitted.Value!.Details.Version }, default);
        Assert.True(addedDraft.Succeeded, addedDraft.Error?.Message);
        var remaining = addedDraft.Value!.Statements.Single(s => s.Number == 6);
        Assert.True(addedDraft.Value.Statements.Single(s => s.Id == data.Child.Id).CanDelete);
        var deleted = await bo.DeleteStatement(id, data.Child.Id, new() { Version = addedDraft.Value.Details.Version }, default);
        Assert.True(deleted.Succeeded, deleted.Error?.Message);
        var survivor = deleted.Value!.Statements.Single(s => s.Id == remaining.Id);
        Assert.Equal("1(a)", survivor.DisplayNumber);
        Assert.Equal(root.Id, survivor.Input!.AdditionalToStatementId);
        Assert.Equal("Draft", survivor.Status);
        _db.ChangeTracker.Clear();
        var restoredRetention = await _db.Set<PropRetainedReserve>().FindAsync(retentionId);
        Assert.NotNull(restoredRetention);
        Assert.Equal(0m, restoredRetention.ReleasedAmount);
        Assert.Equal("Available", restoredRetention.Status);
        var restoredDeficit = await _db.Set<PropDeficit>().FindAsync(sourceDeficitId);
        Assert.NotNull(restoredDeficit);
        Assert.Equal(100m, restoredDeficit.RemainingAmount);
        Assert.Equal(0m, restoredDeficit.ConsumedAmount);
        Assert.Equal("Available", restoredDeficit.Status);
        Assert.False(await _db.Set<PropRetainedReserve>().AnyAsync(r => r.StatementId == data.Child.Id));
        Assert.False(await _db.Set<PropReserveRelease>().AnyAsync(r => r.StatementId == data.Child.Id));
        Assert.False(await _db.Set<PropDeficit>().AnyAsync(d => d.OriginStatementId == data.Child.Id));
        Assert.False(await _db.Set<PropDeficitUse>().AnyAsync(u => u.StatementId == data.Child.Id));
        Assert.False(await _db.Set<PropStatement>().AnyAsync(s => s.Id == data.Child.Id));
        var reopened = await bo.Get(id, default);
        Assert.True(reopened.Succeeded, reopened.Error?.Message);
        Assert.Equal("1(a)", reopened.Value!.Statements.Single(s => s.Id == remaining.Id).DisplayNumber);
    }
}
