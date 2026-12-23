using IRISBackend.DTOs;
using IRISBackend.Models;
using System.Text.Json;

namespace IRISBackend.Services;

public sealed partial class ProportionalContractService
{
    public Task<ServiceResult<PropPanelStatementView>> PanelStatement(int id, int panelId, int statementId, CancellationToken ct) =>
        Run(id, false, false, null, (contract, user) => Task.FromResult(PanelStatementView(contract, panelId, statementId)), ct: ct);

    private PropPanelStatementView PanelStatementView(Contract contract, int panelId, int statementId)
    {
        var panel = contract.ContractPanels.SingleOrDefault(p => p.IdPanel == panelId && p.Role == "Reinsurer");
        Require(panel is not null, "Reinsurer panel not found on this contract.", 404);
        var source = Statement(contract, statementId);
        Require(source.Entries.Any(), "Save the statement in the contract overview before viewing reinsurer amounts.", 409);
        var closing = source.ReinsurerClosings.SingleOrDefault(c => c.IdPanel == panelId && c.IsActive);
        var share = closing?.PartPct ?? (source.AppliedShareBasis == "Written" ? panel.WrittenSharePct : panel.SignedSharePct);
        Require(share is >= 0 and <= 100, "Enter the configured reinsurer share before viewing its statement.", 409);
        var rate = closing is null ? panel.BrokeragePct : closing.ProportionalBrokeragePct;
        Require(closing?.ProportionalBrokerageAmount.HasValue == true || rate is >= 0 and <= 100,
            "Enter the reinsurer brokerage percentage before viewing its statement.", 409);
        Require(source.IsAt100Percent || source.AppliedSharePct is > 0,
            "A positive original share is required to project share-level statement amounts.", 409);
        var precision = Precision(contract);
        var factor = source.IsAt100Percent ? share!.Value / 100m : share!.Value / source.AppliedSharePct!.Value;
        decimal? Part(decimal? amount) => amount.HasValue ? ProportionalCalculations.Round(amount.Value * factor, precision) : null;
        var input = StatementInput(source) ?? new(); // Deserialized copy: never edit the persisted source graph.
        input.Entries = source.Entries.ToDictionary(e => e.Code, e => Part(e.Amount));
        foreach (var rows in input.EntryBreakdowns.Values)
            foreach (var row in rows) row.Amount = Part(row.Amount);
        // Detail rounding can differ by one unit from rounding the parent; retain the exact detail sum.
        StatementEntryBreakdowns.Normalize(input, precision);
        input.EarnedPremium = Part(input.EarnedPremium); input.IncurredLosses = Part(input.IncurredLosses);
        input.OutstandingClaims = Part(input.OutstandingClaims); input.OtherConfirmedExpenses = Part(input.OtherConfirmedExpenses);
        input.IsAt100Percent = false; input.EntriesAreAtShare = true; input.ApplyShareToEntries = true;
        var at100 = source.AmountAt100Percent ?? (source.IsAt100Percent ? source.Balance : source.Balance * 100m / source.AppliedSharePct!.Value);
        var signed = closing?.PremiumSignedLine ?? ProportionalCalculations.Round(at100 * share.Value / 100m, precision);
        var brokerage = closing?.ProportionalBrokerageAmount ?? ProportionalCalculations.Round(signed * rate!.Value / 100m, precision);
        var entries = input.Entries.ToDictionary(e => e.Key, e => e.Value ?? 0m);
        var totals = calculations.Totals(entries, false, share, precision);
        var adjustment = totals.Balance - signed;
        input.Entries["Brokerage"] = entries["Brokerage"] = brokerage;
        var credit = totals.Credit; var debit = totals.Debit;
        void Deduct(decimal amount) { if (amount >= 0) debit += amount; else credit -= amount; }
        if (adjustment != 0) { input.Entries["RoundingAdjustment"] = entries["RoundingAdjustment"] = adjustment; Deduct(adjustment); }
        Deduct(brokerage);
        var result = new StatementCalculationResult(entries, credit, debit, signed - brokerage, signed - brokerage,
            source.AppliedShareBasis, share, false, null, null, [], entries.GetValueOrDefault("InterestOnReserve"),
            entries.GetValueOrDefault("Tax"), [], true, true);
        var dto = StatementDto(contract, source, false) with { Input = input, Calculation = result,
            IsAt100Percent = false, AppliedSharePct = share, Balance = result.Balance, ShareAmount = result.ShareAmount,
            CanEdit = false, CanDelete = false, Closings = [] };
        return new(panelId, panel.IdCounterpartyNavigation?.Name ?? "Reinsurer", share.Value, rate, dto);
    }

    public Task<ServiceResult<PropStatementExcelFile>> ExportPanelStatement(int id, int panelId, int statementId, CancellationToken ct) =>
        Run(id, false, false, null, (contract, user) =>
        {
            var view = PanelStatementView(contract, panelId, statementId); var dto = view.Statement;
            var statement = new PropStatement { Id = dto.Id, Number = dto.Number, Status = dto.Status,
                PeriodStart = dto.PeriodStart, PeriodEnd = dto.PeriodEnd, ExpectedStatementDate = dto.ExpectedStatementDate,
                ExpectedSettlementDate = dto.ExpectedSettlementDate, ReceivingDate = dto.ReceivingDate,
                DraftReceivingDate = dto.DraftReceivingDate, SettledDate = dto.SettledDate,
                IsAt100Percent = false, AppliedShareBasis = dto.AppliedShareBasis, AppliedSharePct = view.SharePct,
                TotalCredit = dto.Calculation!.TotalCredit, TotalDebit = dto.Calculation.TotalDebit,
                Balance = dto.Balance, ShareAmount = dto.ShareAmount, CalculationInputs = JsonSerializer.Serialize(dto.Input),
                Entries = dto.Calculation.Entries.Select(e => new PropStatementEntry { Code = e.Key, Amount = e.Value }).ToList() };
            var items = new List<PropStatementItem> { new("Brokerage", "Brokerage", "Debit") };
            if (dto.Input!.Entries.ContainsKey("RoundingAdjustment")) items.Add(new("RoundingAdjustment", "Rounding adjustment", "Debit"));
            var file = StatementExcelExporter.Create(contract, statement, items, view.Reinsurer);
            return Task.FromResult(file with { FileName = $"Statement-{id}-{ProportionalStatementNumbering.DisplayNumber(contract, Statement(contract, statementId))}-Panel-{panelId}.xlsx" });
        }, ct: ct);
}
