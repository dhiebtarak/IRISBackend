using IRISBackend.DTOs;

namespace IRISBackend.Services;

/// <summary>Server-owned premium/loss totals from optional detail rows in existing input JSON.</summary>
public static class StatementEntryBreakdowns
{
    public static void Normalize(PropStatementRequest input, int precision)
    {
        if (input.EntryBreakdowns is null || input.Entries is null)
            throw new PropCalculationException("Statement entries and detail rows are required.");
        foreach (var (code, rows) in input.EntryBreakdowns)
        {
            if (code is not ("Premium" or "PaidLosses"))
                throw new PropCalculationException("Only Premium and Paid losses support detail rows.");
            if (rows is null || rows.Count > 200)
                throw new PropCalculationException("A statement item supports at most 200 detail rows.");
            if (rows.Count == 0) continue; // Empty/absent details preserve the legacy direct amount.
            decimal total = 0;
            foreach (var row in rows)
            {
                if (row is null || string.IsNullOrWhiteSpace(row.Description) || row.Description.Length > 250)
                    throw new PropCalculationException("Each detail needs a description of at most 250 characters.");
                if (!row.Amount.HasValue || row.Amount < -99999999999999m || row.Amount > 99999999999999m ||
                    decimal.Round(row.Amount.Value, 4) != row.Amount)
                    throw new PropCalculationException("Each detail needs an amount with at most four decimal places within the supported range.");
                row.Description = row.Description.Trim();
                row.Amount = ProportionalCalculations.Round(row.Amount.Value, precision);
                total += row.Amount.Value;
            }
            if (total < -99999999999999m || total > 99999999999999m)
                throw new PropCalculationException("Detail totals exceed supported financial storage.");
            input.Entries[code] = total;
        }
    }
}
