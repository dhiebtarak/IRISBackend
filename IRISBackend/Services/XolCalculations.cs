namespace IRISBackend.Services;

public static class XolCalculations
{
    public static decimal? Capacity(decimal? cover, decimal? retention) => cover.HasValue && retention.HasValue ? cover.Value + retention.Value : null;
    // Both input and output use percentage points: 5.26 * 2m / 4m = 2.63 (%).
    public static decimal? Rol(decimal? ratePct, decimal? epi, decimal? cover) => ratePct is >= 0 and <= 100 && epi is >= 0 and <= 99999999999999m && cover is >= 0.0001m and <= 99999999999999m ? decimal.Round(ratePct.Value * epi.Value / cover.Value, 8, MidpointRounding.AwayFromZero) : null;
    public static decimal? Share(decimal? amount, decimal? percentage, int precision) => amount.HasValue && percentage.HasValue ? decimal.Round(amount.Value * percentage.Value / 100m, precision, MidpointRounding.AwayFromZero) : null;
    public static string InstallmentStatus(DateOnly? expected, DateOnly? settled, DateOnly today) => settled.HasValue ? "Paid" : expected.HasValue && expected < today ? "Overdue" : "Pending";
    public static (decimal Gross, decimal Additional) Adjustment(decimal achievedPremium, decimal ratePct, decimal mdp, int precision)
    {
        if (achievedPremium is < 0 or > 99999999999999m || ratePct is < 0 or > 100 || mdp is < 0 or > 99999999999999m || precision is < 0 or > 4)
            throw new ArgumentOutOfRangeException(nameof(achievedPremium), "Invalid adjustment amounts, rate or currency precision.");
        var gross = achievedPremium * ratePct / 100m;
        return (decimal.Round(gross, precision, MidpointRounding.AwayFromZero),
            decimal.Round(Math.Max(0m, gross - mdp), precision, MidpointRounding.AwayFromZero));
    }
    public static decimal[] InstallmentAmounts(decimal mdp, int count, int precision)
    {
        if(mdp<0 || mdp>99999999999999m || count is <1 or >120 || precision is <0 or >4)
            throw new ArgumentOutOfRangeException(nameof(count));
        var power=(decimal)Math.Pow(10,precision);
        var total=decimal.Round(mdp,precision,MidpointRounding.AwayFromZero)*power;
        var each=decimal.Floor(total/count);var remainder=total-each*count;
        return Enumerable.Range(0,count).Select(index=>(each+(index>=count-remainder?1:0))/power).ToArray();
    }
    public static readonly string[] ReinstatementConditions = ["ProRataCapacityAndPeriod", "ProRataCapacity", "Free"];
}
