using IRISBackend.Models;
using System.Text.Json;

namespace IRISBackend.Services;

/// <summary>Rewinds one unclosed statement inside its transaction; previews restore the graph.</summary>
public static class StatementRevisionService
{
    public static string? BlockReason(Contract contract, PropStatement statement)
    {
        if (statement.ReinsurerClosings.Any(x => x.IsActive) || statement.Status == "Closed" || statement.SettledDate.HasValue)
            return "This statement has closings or a settlement. Add a correction statement for the same period.";
        if (statement.Status is not ("Submitted" or "Draft" or "NotReceived")) return "This statement cannot be edited.";
        if (statement.Status != "Submitted") return null;
        if (statement.Retentions.Any(x => x.Releases.Any())) return "A later statement has used these reserves. Add a correction statement.";
        if (contract.ContractTreatyProp.Deficits.Any(x => x.OriginStatementId == statement.Id && x.Uses.Any())) return "A later statement has used this deficit. Add a correction statement.";
        if (contract.ContractTreatyProp.Statements.Any(x => x.Id != statement.Id && x.Status is "Submitted" or "Closed" && (x.PeriodEnd > statement.PeriodEnd || x.PeriodEnd == statement.PeriodEnd && x.Number > statement.Number)))
            return "A later statement is submitted. Add a correction statement to preserve its balances.";
        return null;
    }

    public sealed class Rewind
    {
        private readonly Contract contract;
        private readonly PropStatement statement;
        public PropRetainedReserve[] Retentions { get; }
        public PropReserveRelease[] Releases { get; }
        public PropDeficit[] Deficits { get; }
        public PropDeficitUse[] Uses { get; }
        private readonly (PropRetainedReserve Row, decimal Released, string Status)[] reserveBalances;
        private readonly (PropDeficit Row, decimal Remaining, decimal Consumed, string Status)[] deficitBalances;
        public string Ledger { get; }
        public Rewind(Contract contract, PropStatement statement)
        {
            this.contract = contract; this.statement = statement;
            Retentions = statement.Retentions.ToArray(); Releases = statement.Releases.ToArray();
            Deficits = contract.ContractTreatyProp.Deficits.Where(x => x.OriginStatementId == statement.Id).ToArray();
            Uses = contract.ContractTreatyProp.Deficits.SelectMany(x => x.Uses).Where(x => x.StatementId == statement.Id).ToArray();
            reserveBalances = Releases.Select(x => x.Retention).Distinct().Select(x => (x, x.ReleasedAmount, x.Status)).ToArray();
            deficitBalances = Uses.Select(x => x.Deficit).Concat(Deficits).Distinct().Select(x => (x, x.RemainingAmount, x.ConsumedAmount, x.Status)).ToArray();
            Ledger = JsonSerializer.Serialize(new {
                Retentions = Retentions.Select(x => new { x.Id, x.Kind, x.OriginalAmount, x.ReleasedAmount, x.RatePct, x.InterestPct, x.TaxPct }),
                Releases = Releases.Select(x => new { x.Id, x.RetentionId, x.Amount, x.InterestAmount, x.TaxAmount }),
                Deficits = Deficits.Select(x => new { x.Id, x.OriginalAmount, x.RemainingAmount }),
                Uses = Uses.Select(x => new { x.Id, x.DeficitId, x.Amount }) });
            foreach (var release in Releases) {
                release.Retention.ReleasedAmount -= release.Amount;
                release.Retention.Status = release.Retention.ReleasedAmount == 0 ? "Available" : "PartiallyReleased";
                release.Retention.Releases.Remove(release); statement.Releases.Remove(release);
            }
            foreach (var row in Retentions) statement.Retentions.Remove(row);
            foreach (var row in Deficits) { row.RemainingAmount = 0; row.ConsumedAmount = 0; row.Status = "Revised"; }
            foreach (var use in Uses) {
                use.Deficit.RemainingAmount += use.Amount; use.Deficit.ConsumedAmount -= use.Amount;
                use.Deficit.Status = use.Deficit.ConsumedAmount == 0 ? "Available" : "PartiallyUsed";
                use.Deficit.Uses.Remove(use);
            }
        }
        public void Restore()
        {
            foreach (var row in reserveBalances) { row.Row.ReleasedAmount = row.Released; row.Row.Status = row.Status; }
            foreach (var row in deficitBalances) { row.Row.RemainingAmount = row.Remaining; row.Row.ConsumedAmount = row.Consumed; row.Row.Status = row.Status; }
            foreach (var row in Retentions) statement.Retentions.Add(row);
            foreach (var row in Releases) { statement.Releases.Add(row); row.Retention.Releases.Add(row); }
            foreach (var row in Uses) row.Deficit.Uses.Add(row);
        }
    }
}
