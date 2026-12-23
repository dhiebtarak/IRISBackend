using IRISBackend.Models;
using IRISBackend.Services;
using Xunit;

namespace IRISBackend.Tests;

public sealed class ProportionalStatementNumberingTests
{
    [Theory]
    [InlineData(0, "1")]
    [InlineData(1, "1(a)")]
    [InlineData(25, "1(y)")]
    [InlineData(26, "1(z)")]
    [InlineData(27, "1(aa)")]
    public void SurplusLabelsUsePeriodAndAlphabeticalOrderWithoutChangingStoredNumbers(int index, string expected)
    {
        var contract = new Contract { TypeOfBusiness = ContractTypeNames.TreatyProportionalSurplus, ContractTreatyProp = new() };
        var siblings = Enumerable.Range(0, 28).Select(i => new PropStatement {
            Id = i + 1, Number = i == 0 ? 1 : i + 4,
            PeriodStart = new(2026, 1, 1), PeriodEnd = new(2026, 3, 31) }).ToArray();
        foreach (var row in siblings.Reverse()) contract.ContractTreatyProp.Statements.Add(row);
        contract.ContractTreatyProp.Statements.Add(new() { Id = 100, Number = 2, PeriodStart = new(2026, 4, 1), PeriodEnd = new(2026, 6, 30) });
        var stored = siblings[index].Number;
        Assert.Equal(expected, ProportionalStatementNumbering.DisplayNumber(contract, siblings[index]));
        Assert.Equal(stored, siblings[index].Number);
        Assert.Equal("2", ProportionalStatementNumbering.DisplayNumber(contract, contract.ContractTreatyProp.Statements.Last()));
    }

    [Fact]
    public void QuotaShareLabelsGroupAdditionsWithoutChangingStoredNumbers()
    {
        var contract = new Contract { TypeOfBusiness = ContractTypeNames.TreatyProportionalQuotaShare, ContractTreatyProp = new() };
        var original = new PropStatement { Id = 1, Number = 1, PeriodStart = new(2026, 1, 1), PeriodEnd = new(2026, 3, 31) };
        var addition = new PropStatement { Id = 5, Number = 5, PeriodStart = original.PeriodStart, PeriodEnd = original.PeriodEnd };
        contract.ContractTreatyProp.Statements.Add(original);
        contract.ContractTreatyProp.Statements.Add(addition);
        Assert.Equal("1", ProportionalStatementNumbering.DisplayNumber(contract, original));
        Assert.Equal("1(a)", ProportionalStatementNumbering.DisplayNumber(contract, addition));
        Assert.Equal(5, addition.Number);
    }
}

public sealed partial class OutgoingRemittanceIntegrationTests
{
    [Theory]
    [InlineData("Surplus", "1", "1(a)", "1(b)")]
    [InlineData("QuotaShare", "1", "1(a)", "1(b)")]
    public async Task ProportionalAdditionalStatementDisplayNumbersPersistThroughApiAndExcel(
        string kind, string originalLabel, string firstLabel, string secondLabel)
    {
        var fo = Prop();
        var created = await fo.Save(null, await PropRequest(kind), default);
        Assert.True(created.Succeeded, created.Error?.Message);
        var id = created.Value!.ContractId;
        var configured = await fo.SaveFrequency(id, new() { Version = created.Value.Details.Version }, default);
        Assert.True(configured.Succeeded, configured.Error?.Message);
        var original = configured.Value!.Statements[0];
        Assert.Equal("1", original.DisplayNumber);
        var bo = Prop("Back Officer");
        var added = await bo.AddStatement(id, original.Id, new() { Version = configured.Value.Details.Version }, default);
        Assert.True(added.Succeeded, added.Error?.Message);
        var first = added.Value!.Statements.Single(s => s.Number == 5);
        Assert.Equal(firstLabel, first.DisplayNumber);
        Assert.Equal(originalLabel, added.Value.Statements.Single(s => s.Id == original.Id).DisplayNumber);
        // Adding from a child still stays in the same period and continues its alphabet.
        var next = await bo.AddStatement(id, first.Id, new() { Version = added.Value.Details.Version }, default);
        Assert.True(next.Succeeded, next.Error?.Message);
        var second = next.Value!.Statements.Single(s => s.Number == 6);
        Assert.Equal(secondLabel, second.DisplayNumber);
        var reopened = await bo.Get(id, default);
        Assert.True(reopened.Succeeded, reopened.Error?.Message);
        Assert.Equal(originalLabel, reopened.Value!.Statements.Single(s => s.Id == original.Id).DisplayNumber);
        Assert.Equal(firstLabel, reopened.Value.Statements.Single(s => s.Id == first.Id).DisplayNumber);
        Assert.Equal(secondLabel, reopened.Value.Statements.Single(s => s.Id == second.Id).DisplayNumber);
        Assert.Equal("2", reopened.Value.Statements.Single(s => s.Number == 2).DisplayNumber);
        Assert.Equal(original.PeriodStart, second.PeriodStart);
        Assert.Equal(original.PeriodEnd, second.PeriodEnd);
        Assert.Equal(1, reopened.Value.Statements.Single(s => s.Id == original.Id).Number);
        Assert.Equal(5, reopened.Value.Statements.Single(s => s.Id == first.Id).Number);
        var export = await bo.ExportStatement(id, first.Id, default);
        Assert.True(export.Succeeded, export.Error?.Message);
        Assert.Equal($"Statement-{id}-{firstLabel}.xlsx", export.Value!.FileName);
        Assert.Contains(firstLabel, StatementExcelExportTests.ReadSheet(export.Value).ToString());
    }
}
