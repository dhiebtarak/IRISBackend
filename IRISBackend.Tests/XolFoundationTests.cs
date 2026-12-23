using IRISBackend.DTOs;
using IRISBackend.Services;
using IRISBackend.Validators;
using Xunit;
namespace IRISBackend.Tests;

public sealed class XolFoundationTests
{
    [Fact]
    public void PercentagesUsePercentagePointsAndCapacityUsesBothAmounts()
    {
        Assert.Equal(5000000m, XolCalculations.Capacity(4000000m, 1000000m));
        Assert.Equal(2.63m, XolCalculations.Rol(5.26m, 2000000m, 4000000m));
        Assert.Equal(150000m, XolCalculations.Share(5000000m, 3m, 3));
        Assert.Null(XolCalculations.Share(5000000m, null, 3)); Assert.Null(XolCalculations.Capacity(5m, null)); Assert.Null(XolCalculations.Rol(5m, 10m, 0m));
    }
    [Theory]
    [InlineData("2026-01-01", null, "Overdue")]
    [InlineData("2026-11-24", null, "Pending")]
    [InlineData("2026-12-01", null, "Pending")]
    [InlineData("2026-01-01", "2026-02-01", "Paid")]
    public void InstallmentStatusFollowsDates(string expected, string? settled, string status) => Assert.Equal(status, XolCalculations.InstallmentStatus(DateOnly.Parse(expected), settled is null ? null : DateOnly.Parse(settled), new(2026, 11, 24)));
    [Fact]
    public void IncompleteDraftIsValidButValidatedCreationRequiresIdentityAndTerms()
    {
        var validator = new XolContractRequestValidator(); Assert.True(validator.Validate(new XolContractRequest()).IsValid); Assert.False(validator.Validate(new XolContractRequest() { SaveDraft = false }).IsValid);
        Assert.False(validator.Validate(new XolContractRequest() { Memo = new string('x', 501) }).IsValid); Assert.False(validator.Validate(new XolContractRequest() { WrittenSharePct = 101 }).IsValid);
    }
    [Fact]
    public void LayerValidationRejectsNegativeAmountsAndMismatchedRowsWithoutEnforcingMdpTotal()
    {
        var v = new XolLayerRequestValidator(); var l = new XolLayerRequest { Cover = 4000000, Retention = 1000000, Epi = 2000000, Mdp = 96000, AdjustablePremiumRatePct = 5.26m, NumberOfInstallments = 1, Installments = [new(1, null, 1m, null)] };
        Assert.True(v.Validate(l).IsValid); l.Retention = -1; Assert.False(v.Validate(l).IsValid); l.Retention = 0; l.AdjustablePremiumRatePct = 101; Assert.False(v.Validate(l).IsValid);
        l.AdjustablePremiumRatePct = 5.26m; l.NumberOfInstallments = 2; Assert.False(v.Validate(l).IsValid);
    }
    [Fact]
    public void DecimalTextIsReadWithoutFloatingPointConversion()
    {
        var request=System.Text.Json.JsonSerializer.Deserialize<XolContractRequest>("{\"layers\":[{\"cover\":\"4000000\",\"adjustablePremiumRatePct\":\"5.26\",\"installments\":[{\"sequence\":1,\"amount\":\"123.4500\"}]}]}",new System.Text.Json.JsonSerializerOptions(System.Text.Json.JsonSerializerDefaults.Web))!;
        Assert.Equal(5.26m,request.Layers[0].AdjustablePremiumRatePct);
        Assert.Equal(123.4500m,request.Layers[0].Installments[0].Amount);
    }
}
