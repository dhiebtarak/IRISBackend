using System.IO.Compression;
using System.Xml.Linq;
using IRISBackend.Models;
using IRISBackend.Services;
using Xunit;

namespace IRISBackend.Tests;

public sealed class StatementExcelExportTests
{
    internal static XDocument ReadSheet(PropStatementExcelFile file)
    {
        using var stream = new MemoryStream(file.Content);
        using var zip = new ZipArchive(stream, ZipArchiveMode.Read);
        using var sheet = zip.GetEntry("xl/worksheets/sheet1.xml")!.Open();
        return XDocument.Load(sheet);
    }

    [Fact]
    public void WorkbookContainsSavedRowsTotalsMetadataAndLiteralText()
    {
        var contract = new Contract { IdContract = 42, Name = "=1+1 & Treaty", Umr = "QS-2026",
            InceptionDate = new(2026, 1, 1), IdCurrencyNavigation = new() { CurrencyCode = "TND" },
            IdCounterpartyNavigation = new() { Name = "Cedent" } };
        var statement = new PropStatement { Number = 5, Status = "Draft", PeriodStart = new(2026, 1, 1),
            PeriodEnd = new(2026, 3, 31), ExpectedStatementDate = new(2026, 4, 30),
            ExpectedSettlementDate = new(2026, 5, 31), TotalCredit = 102, TotalDebit = 20,
            Balance = 82, ShareAmount = 16.4m, AppliedSharePct = 20 };
        statement.Entries.Add(new() { Code = "Premium", Amount = 100 });
        statement.Entries.Add(new() { Code = "Tax", Amount = -2 });
        statement.Entries.Add(new() { Code = "Commission", Amount = 20 });
        var file = StatementExcelExporter.Create(contract, statement);
        Assert.Equal("Statement-42-5.xlsx", file.FileName);
        using var stream = new MemoryStream(file.Content);
        using var zip = new ZipArchive(stream, ZipArchiveMode.Read);
        foreach (var path in new[] { "[Content_Types].xml", "_rels/.rels", "xl/workbook.xml",
            "xl/_rels/workbook.xml.rels", "xl/worksheets/sheet1.xml" })
            Assert.NotNull(zip.GetEntry(path));
        var sheet = ReadSheet(file);
        XNamespace ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main";
        Assert.Empty(sheet.Descendants(ns + "f"));
        var rows = sheet.Descendants(ns + "row").Select(row => row.Elements(ns + "c")
            .Select(cell => cell.Value).ToArray()).ToArray();
        Assert.Contains(rows, row => row.SequenceEqual(new[] { "Contract", "=1+1 & Treaty" }));
        Assert.Contains(rows, row => row.SequenceEqual(new[] { "Tax", "Credit", "-2" }));
        Assert.Contains(rows, row => row.SequenceEqual(new[] { "Balance", "", "82" }));
        Assert.Contains(rows, row => row.SequenceEqual(new[] { "Statement amount", "", "16.4" }));
        Assert.Contains(rows, row => row.SequenceEqual(new[] { "Currency", "TND" }));
        Assert.Equal(100, statement.Entries.Single(e => e.Code == "Premium").Amount);
        Assert.Equal("Draft", statement.Status);
    }

    [Fact]
    public void AmountsBeyondExcelPrecisionArePreservedAsExactText()
    {
        var statement = new PropStatement { Number = 1, Balance = 12345678901234.5678m };
        var sheet = ReadSheet(StatementExcelExporter.Create(new() { IdContract = 1 }, statement));
        XNamespace ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main";
        var cell = sheet.Descendants(ns + "c").Single(c => c.Value == "12345678901234.5678");
        Assert.Equal("inlineStr", cell.Attribute("t")?.Value);
    }
}

public sealed partial class OutgoingRemittanceIntegrationTests
{
    [Fact]
    public async Task ProportionalExcelExportsSavedStatementWithoutMutationAndEnforcesContractScope()
    {
        var fo = Prop();
        var created = await fo.Save(null, await PropRequest(), default);
        Assert.True(created.Succeeded, created.Error?.Message);
        var id = created.Value!.ContractId;
        var configured = await fo.SaveFrequency(id, new() { Version = created.Value.Details.Version }, default);
        Assert.True(configured.Succeeded, configured.Error?.Message);
        var statement = configured.Value!.Statements[0];
        var saved = await Prop("Back Officer").SaveStatement(id, statement.Id, new() {
            Version = configured.Value.Details.Version, SaveDraft = true,
            Entries = new() { ["Premium"] = 1234.567m } }, default);
        Assert.True(saved.Succeeded, saved.Error?.Message);
        var version = saved.Value!.Details.Version;
        var exported = await Prop("Back Officer").ExportStatement(id, statement.Id, default);
        Assert.True(exported.Succeeded, exported.Error?.Message);
        Assert.Contains("1234.567", StatementExcelExportTests.ReadSheet(exported.Value!).ToString());
        var reopened = await fo.Get(id, default);
        Assert.Equal(version, reopened.Value!.Details.Version);
        Assert.Equal("Draft", reopened.Value.Statements[0].Status);
        var other = await fo.Save(null, await PropRequest(), default);
        Assert.Equal(404, (await fo.ExportStatement(other.Value!.ContractId, statement.Id, default)).StatusCode);
        Assert.Equal(403, (await Prop("Front Officer", "finance-user").ExportStatement(id, statement.Id, default)).StatusCode);
        Assert.Equal(404, (await fo.ExportStatement(id, int.MaxValue, default)).StatusCode);
    }
}
