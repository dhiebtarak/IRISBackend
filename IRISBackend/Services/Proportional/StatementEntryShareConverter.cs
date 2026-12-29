using IRISBackend.DTOs;
using IRISBackend.Models;

namespace IRISBackend.Services;

/// <summary>Converts editable rows once; totals then use those rows without a second share deduction.
/// The conversion flags are saved in the existing calculation-input JSON for repeat/reopen safety.</summary>
public static class StatementEntryShareConverter
{
    public static void Normalize(Contract contract, PropStatementRequest input, int precision)
    {
        if (!input.ApplyShareToEntries.HasValue) return; // Preserve historical statement semantics.
        var toShare = input.ApplyShareToEntries.Value;
        if (toShare != input.EntriesAreAtShare)
        {
            var percentage = contract.SignedSharePctCedent;
            if (percentage is null or <= 0)
                throw new PropCalculationException("Enter a positive contract signed share before converting statement rows.");
            decimal? Convert(decimal? value) => value.HasValue
                ? ProportionalCalculations.Round(toShare ? value.Value * percentage.Value / 100m : value.Value * 100m / percentage.Value, precision)
                : null;
            foreach (var code in input.Entries.Keys.ToArray()) input.Entries[code] = Convert(input.Entries[code]);
            foreach (var rows in input.EntryBreakdowns.Values)
                foreach (var row in rows) row.Amount = Convert(row.Amount);
            input.EarnedPremium = Convert(input.EarnedPremium);
            input.IncurredLosses = Convert(input.IncurredLosses);
            input.OutstandingClaims = Convert(input.OutstandingClaims);
            input.OtherConfirmedExpenses = Convert(input.OtherConfirmedExpenses);
            input.EntriesAreAtShare = toShare;
        }
        input.IsAt100Percent = !input.EntriesAreAtShare;
    }
}
