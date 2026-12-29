using System.Globalization;
using System.IO.Compression;
using System.Text.Json;
using System.Xml.Linq;
using IRISBackend.DTOs;
using IRISBackend.Models;

namespace IRISBackend.Services;

public sealed record PropStatementExcelFile(byte[] Content, string FileName)
{
    public const string ContentType = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
}

/// <summary>Exports persisted statement values without recalculating or changing financial data.</summary>
public static class StatementExcelExporter
{
    private static readonly XNamespace Sheet = "http://schemas.openxmlformats.org/spreadsheetml/2006/main";
    private static readonly XNamespace Rel = "http://schemas.openxmlformats.org/package/2006/relationships";

    public static PropStatementExcelFile Create(Contract contract, PropStatement statement, IEnumerable<PropStatementItem>? additionalItems = null, string? reinsurer = null)
    {
        var rows = new List<XElement>();
        void Row(params object?[] values) => rows.Add(new XElement(Sheet + "row",
            new XAttribute("r", rows.Count + 1), values.Select((value, index) =>
                Cell(((char)('A' + index)).ToString() + (rows.Count + 1), value))));
        var input = string.IsNullOrEmpty(statement.CalculationInputs) ? null :
            JsonSerializer.Deserialize<PropStatementRequest>(statement.CalculationInputs);
        var displayNumber = ProportionalStatementNumbering.DisplayNumber(contract, statement);
        Row("Proportional statement", displayNumber);
        Row("Contract", contract.Name);
        Row("UMR", contract.Umr);
        if (reinsurer is not null) Row("Reinsurer", reinsurer);
        Row("Cedent", contract.IdCounterpartyNavigation?.Name);
        Row("Currency", contract.IdCurrencyNavigation?.CurrencyCode);
        Row("Period", statement.PeriodStart.ToString("yyyy-MM-dd"), statement.PeriodEnd.ToString("yyyy-MM-dd"));
        Row("Underwriting year", input?.UnderwritingYear ?? contract.InceptionDate?.Year);
        Row("Statement year", input?.StatementYear ?? statement.PeriodEnd.Year);
        Row("Status", statement.Status);
        Row("Amount basis", statement.IsAt100Percent ? "100% treaty amounts" : "Share amounts");
        Row("Applied share", statement.AppliedShareBasis, statement.AppliedSharePct);
        Row("Expected statement", statement.ExpectedStatementDate.ToString("yyyy-MM-dd"));
        Row("Receiving date", (statement.ReceivingDate ?? statement.DraftReceivingDate)?.ToString("yyyy-MM-dd"));
        Row("Expected settlement", statement.ExpectedSettlementDate.ToString("yyyy-MM-dd"));
        Row("Settled date", statement.SettledDate?.ToString("yyyy-MM-dd"));
        Row("Item", "Side", "Amount");
        foreach (var item in StatementCalculationService.Items.Concat(additionalItems ?? []))
        {
            var amount = statement.Entries.SingleOrDefault(e => e.Code == item.Code)?.Amount;
            var side = amount < 0 ? item.Side == "Credit" ? "Debit" : "Credit" : item.Side;
            Row(item.Label, side, amount);
            if (input?.EntryBreakdowns?.TryGetValue(item.Code, out var details) == true)
                foreach (var detail in details) Row("  " + detail.Description, "Detail", detail.Amount);
        }
        Row("Total credit", null, statement.TotalCredit);
        Row("Total debit", null, statement.TotalDebit);
        Row("Balance", null, statement.Balance);
        Row("Statement amount", null, statement.ShareAmount);

        using var output = new MemoryStream();
        using (var zip = new ZipArchive(output, ZipArchiveMode.Create, true))
        {
            void Part(string path, XDocument xml)
            {
                using var stream = zip.CreateEntry(path).Open();
                xml.Save(stream);
            }
            XNamespace types = "http://schemas.openxmlformats.org/package/2006/content-types";
            Part("[Content_Types].xml", new(new XElement(types + "Types",
                new XElement(types + "Default", new XAttribute("Extension", "rels"), new XAttribute("ContentType", "application/vnd.openxmlformats-package.relationships+xml")),
                new XElement(types + "Default", new XAttribute("Extension", "xml"), new XAttribute("ContentType", "application/xml")),
                Override(types, "/xl/workbook.xml", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"),
                Override(types, "/xl/worksheets/sheet1.xml", "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"))));
            Part("_rels/.rels", new(new XElement(Rel + "Relationships",
                Relationship("rId1", "officeDocument", "xl/workbook.xml"))));
            XNamespace officeRel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships";
            Part("xl/workbook.xml", new(new XElement(Sheet + "workbook",
                new XElement(Sheet + "sheets", new XElement(Sheet + "sheet",
                    new XAttribute("name", "Statement"), new XAttribute("sheetId", 1), new XAttribute(officeRel + "id", "rId1"))))));
            Part("xl/_rels/workbook.xml.rels", new(new XElement(Rel + "Relationships",
                Relationship("rId1", "worksheet", "worksheets/sheet1.xml"))));
            Part("xl/worksheets/sheet1.xml", new(new XElement(Sheet + "worksheet",
                new XElement(Sheet + "cols",
                    Column(1, 42), Column(2, 30), Column(3, 24)),
                new XElement(Sheet + "sheetData", rows))));
        }
        return new(output.ToArray(), $"Statement-{contract.IdContract}-{displayNumber}.xlsx");
    }

    private static XElement Cell(string address, object? value)
    {
        var cell = new XElement(Sheet + "c", new XAttribute("r", address));
        if (value is null) return cell;
        var text = Convert.ToString(value, CultureInfo.InvariantCulture) ?? "";
        // Excel numbers have 15 significant digits. Preserve larger decimal values as exact text.
        var numeric = value is decimal or int &&
            text.Replace("-", "").Replace(".", "").TrimStart('0').Length <= 15;
        cell.Add(new XAttribute("t", numeric ? "n" : "inlineStr"));
        cell.Add(numeric ? new XElement(Sheet + "v", text) :
            new XElement(Sheet + "is", new XElement(Sheet + "t", new XAttribute(XNamespace.Xml + "space", "preserve"), text)));
        return cell;
    }

    private static XElement Column(int index, int width) => new(Sheet + "col",
        new XAttribute("min", index), new XAttribute("max", index), new XAttribute("width", width), new XAttribute("customWidth", 1));
    private static XElement Override(XNamespace ns, string path, string type) => new(ns + "Override",
        new XAttribute("PartName", path), new XAttribute("ContentType", type));
    private static XElement Relationship(string id, string type, string target) => new(Rel + "Relationship",
        new XAttribute("Id", id), new XAttribute("Type", "http://schemas.openxmlformats.org/officeDocument/2006/relationships/" + type), new XAttribute("Target", target));
}
