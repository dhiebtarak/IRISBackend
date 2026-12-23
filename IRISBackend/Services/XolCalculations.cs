namespace IRISBackend.Services;

public static class XolCalculations
{
    public static decimal? Capacity(decimal? cover, decimal? retention) => cover.HasValue && retention.HasValue ? cover.Value + retention.Value : null;
    // Both input and output use percentage points: 5.26 * 2m / 4m = 2.63 (%).
    public static decimal? Rol(decimal? ratePct, decimal? epi, decimal? cover) => ratePct is >= 0 and <= 100 && epi is >= 0 and <= 99999999999999m && cover is >= 0.0001m and <= 99999999999999m ? decimal.Round(ratePct.Value * epi.Value / cover.Value, 8, MidpointRounding.AwayFromZero) : null;
    public static decimal? Share(decimal? amount, decimal? percentage, int precision) => amount.HasValue && percentage.HasValue ? decimal.Round(amount.Value * percentage.Value / 100m, precision, MidpointRounding.AwayFromZero) : null;
    public static string InstallmentStatus(DateOnly? expected, DateOnly? settled, DateOnly today) => settled.HasValue ? "Paid" : expected.HasValue && expected < today ? "Overdue" : "Pending";
    public static readonly string[] ReinstatementConditions = ["ProRataCapacityAndPeriod", "ProRataCapacity", "Free"];
}
