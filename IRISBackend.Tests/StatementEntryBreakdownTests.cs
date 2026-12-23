using System.Text.Json;
using IRISBackend.DTOs;
using IRISBackend.Models;
using IRISBackend.Services;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace IRISBackend.Tests;

public sealed class StatementEntryBreakdownTests
{
    internal static PropStatementRequest Input() => new()
    {
        Entries = new() { ["Premium"] = 9999, ["PaidLosses"] = 9999 },
        EntryBreakdowns = new()
        {
            ["Premium"] = [new() { Description = " Theft ", Amount = 100 }, new() { Description = "Water leakage", Amount = 20.125m }],
            ["PaidLosses"] = [new() { Description = "Theft", Amount = 10.1m }, new() { Description = "Water leakage", Amount = 0.2m }]
        }
    };

    [Fact]
    public void DetailTotalsOverrideForgedParentsAndDriveCommissionLossRatioAndShareConversion()
    {
        var input = Input();
        input.ApplyShareToEntries = true;
        var contract = new Contract { SignedSharePctCedent = 40, IdCurrencyNavigation = new() { DecimalPlaces = 3 },
            ContractTreatyProp = new() { CommissionPct = 10, PremiumBase = "Premium", LossRatioBase = "PaidLosses" } };
        var service = new StatementCalculationService(new(), new(), new(), new());
        var result = service.Calculate(contract, new(), input);
        Assert.Equal(48.05m, result.Entries["Premium"]);
        Assert.Equal(4.12m, result.Entries["PaidLosses"]);
        Assert.Equal(4.805m, result.Entries["Commission"]);
        Assert.Equal("Theft", input.EntryBreakdowns["Premium"][0].Description);
        Assert.Equal(40m, input.EntryBreakdowns["Premium"][0].Amount);
        Assert.Equal(result.Entries["Premium"], input.EntryBreakdowns["Premium"].Sum(r => r.Amount));
        var repeated = service.Calculate(contract, new(), input);
        Assert.Equal(result.Balance, repeated.Balance);
        Assert.Equal(40m, input.EntryBreakdowns["Premium"][0].Amount);
        input.ApplyShareToEntries = false;
        var full = service.Calculate(contract, new(), input);
        Assert.Equal(120.125m, full.Entries["Premium"]);
        Assert.Equal(10.3m, full.Entries["PaidLosses"]);
    }

    [Fact]
    public void RoundedSubrowsAlwaysSumToRoundedParentAndSupportNegativeAmounts()
    {
        var input = Input();
        input.EntryBreakdowns["Premium"] = [new() { Description = "First", Amount = .015m }, new() { Description = "Adjustment", Amount = -.005m }];
        StatementEntryBreakdowns.Normalize(input, 2);
        Assert.Equal(.01m, input.Entries["Premium"]);
        Assert.Equal(.02m, input.EntryBreakdowns["Premium"][0].Amount);
        Assert.Equal(-.01m, input.EntryBreakdowns["Premium"][1].Amount);
    }

    [Theory]
    [InlineData("code")][InlineData("description")][InlineData("long-description")]
    [InlineData("amount")][InlineData("precision")][InlineData("range")]
    [InlineData("total")][InlineData("null-row")][InlineData("null-list")][InlineData("too-many")]
    public void InvalidDetailRowsAreRejected(string kind)
    {
        var input = Input();
        var row = input.EntryBreakdowns["Premium"][0];
        switch (kind)
        {
            case "code": input.EntryBreakdowns["Commission"] = []; break;
            case "description": row.Description = " "; break;
            case "long-description": row.Description = new string('a', 251); break;
            case "amount": row.Amount = null; break;
            case "precision": row.Amount = .00001m; break;
            case "range": row.Amount = decimal.MinValue; break;
            case "total": row.Amount = 99999999999999m; break;
            case "null-row": input.EntryBreakdowns["Premium"][0] = null!; break;
            case "null-list": input.EntryBreakdowns["Premium"] = null!; break;
            case "too-many": input.EntryBreakdowns["Premium"] = Enumerable.Repeat(row, 201).ToList(); break;
        }
        Assert.Throws<PropCalculationException>(() => StatementEntryBreakdowns.Normalize(input, 3));
    }

    [Fact]
    public void LegacyJsonAndEmptyDetailsPreserveDirectAmounts()
    {
        var input = JsonSerializer.Deserialize<PropStatementRequest>("""{"Entries":{"Premium":"100.125"}}""")!;
        StatementEntryBreakdowns.Normalize(input, 3);
        Assert.Equal(100.125m, input.Entries["Premium"]);
        input.EntryBreakdowns["Premium"] = [];
        StatementEntryBreakdowns.Normalize(input, 3);
        Assert.Equal(100.125m, input.Entries["Premium"]);
    }
}

public sealed partial class OutgoingRemittanceIntegrationTests
{
    [Theory]
    [InlineData("Surplus", true, false)]
    [InlineData("QuotaShare", false, false)]
    [InlineData("Surplus", true, true)]
    public async Task ProportionalStatementDetailsSaveReopenAndExport(string kind, bool draft, bool additional)
    {
        var contract = await ContractForUnsavedAdditional(kind);
        var source = contract.Statements[0];
        var request = StatementEntryBreakdownTests.Input();
        request.Version = contract.Details.Version;
        request.SaveDraft = draft;
        request.ReceivingDate = draft ? null : source.PeriodEnd;
        var bo = Prop("Back Officer");
        var saved = additional
            ? await bo.SaveAdditionalStatement(contract.ContractId, source.Id, request, default)
            : await bo.SaveStatement(contract.ContractId, source.Id, request, default);
        Assert.True(saved.Succeeded, saved.Error?.Message);
        var id = additional ? saved.Value!.Statements.Single(s => s.Number == 5).Id : source.Id;
        _db.ChangeTracker.Clear();
        var reopened = await bo.Get(contract.ContractId, default);
        var statement = reopened.Value!.Statements.Single(s => s.Id == id);
        Assert.Equal(120.125m, statement.Input!.Entries["Premium"]);
        Assert.Equal(10.3m, statement.Input.Entries["PaidLosses"]);
        Assert.Equal(2, statement.Input.EntryBreakdowns["Premium"].Count);
        Assert.Equal("Theft", statement.Input.EntryBreakdowns["Premium"][0].Description);
        Assert.Equal(draft ? "Draft" : "Submitted", statement.Status);
        var export = await bo.ExportStatement(contract.ContractId, id, default);
        Assert.True(export.Succeeded, export.Error?.Message);
        var xml = StatementExcelExportTests.ReadSheet(export.Value!).ToString();
        Assert.Contains("Water leakage", xml);
        Assert.Contains("20.125", xml);
        Assert.Contains("10.3", xml);
        var version = reopened.Value.Details.Version;
        statement.Input.Version = version;
        statement.Input.EntryBreakdowns["Premium"][0].Amount = 110;
        var edited = await bo.SaveStatement(contract.ContractId, id, statement.Input, default);
        Assert.True(edited.Succeeded, edited.Error?.Message);
        Assert.Equal(130.125m, edited.Value!.Statements.Single(s => s.Id == id).Input!.Entries["Premium"]);
        Assert.Contains("EntryBreakdowns", edited.Value.Statements.Single(s => s.Id == id).Input!.Revisions.Last().PreviousInputs!);
    }

    [Fact]
    public async Task ProportionalStatementInvalidDetailsDoNotCreateAnAdditionalRow()
    {
        var contract = await ContractForUnsavedAdditional();
        var request = StatementEntryBreakdownTests.Input();
        request.Version = contract.Details.Version;
        request.EntryBreakdowns["Premium"][0].Description = "";
        var bo = Prop("Back Officer");
        var result = await bo.SaveAdditionalStatement(contract.ContractId, contract.Statements[0].Id, request, default);
        Assert.Equal(400, result.StatusCode);
        _db.ChangeTracker.Clear();
        Assert.Equal(4, await _db.Set<PropStatement>().CountAsync());
        Assert.Equal(contract.Details.Version, (await bo.Get(contract.ContractId, default)).Value!.Details.Version);
    }
}
