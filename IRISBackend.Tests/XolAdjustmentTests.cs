using System.Globalization;
using IRISBackend.Services;
using Xunit;
namespace IRISBackend.Tests;
public sealed class XolAdjustmentTests
{
    [Theory]
    [InlineData("2150000", "5.26", "96000", 3, "113090", "17090")]
    [InlineData("1000000", "5.26", "96000", 3, "52600", "0")]
    [InlineData("1900000", "5.26", "96000", 3, "99940", "3940")]
    [InlineData("0", "5.26", "96000", 3, "0", "0")]
    [InlineData("100", "0", "0", 2, "0", "0")]
    [InlineData("100.005", "100", "0", 2, "100.01", "100.01")]
    [InlineData("99999999999999", "100", "0", 4, "99999999999999", "99999999999999")]
    public void AdjustmentUsesConfirmedFormulaAndCurrencyRounding(string achieved, string rate, string mdp, int precision, string gross, string additional)
    {
        decimal Parse(string s) => decimal.Parse(s, CultureInfo.InvariantCulture);
        var result = XolCalculations.Adjustment(Parse(achieved), Parse(rate), Parse(mdp), precision);
        Assert.Equal(Parse(gross), result.Gross);
        Assert.Equal(Parse(additional), result.Additional);
    }
}
