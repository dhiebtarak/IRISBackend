using IRISBackend.DTOs;
using IRISBackend.Services;
using Xunit;

namespace IRISBackend.Tests;

public sealed class StatementFrequencyDelayTests
{
    [Theory]
    [InlineData(2026, 7, 31)]
    [InlineData(2026, 10, 30)]
    [InlineData(2027, 1, 30)]
    [InlineData(2027, 4, 30)]
    [InlineData(2028, 1, 31)]
    [InlineData(2026, 5, 15)]
    public void FourWeeksMatchesOneCalendarMonth(int year, int month, int day)
    {
        var dates = new StatementFrequencyCalculator();
        var start = new DateOnly(year, month, day);
        Assert.Equal(dates.AddDelay(start, "Months", 1), dates.AddDelay(start, "Weeks", 4));
    }

    [Theory]
    [InlineData("Quarterly")]
    [InlineData("HalfYearly")]
    public void EquivalentDelaysProduceTheSameStatementAndSettlementSchedule(string frequency)
    {
        var dates = new StatementFrequencyCalculator();
        var monthly = dates.Generate(new(2026, 1, 1), new(2026, 12, 31),
            new() { Frequency = frequency, StatementDelay = 4, SettlementDelay = 1 });
        var weekly = dates.Generate(new(2026, 1, 1), new(2026, 12, 31),
            new() { Frequency = frequency, StatementDelayUnit = "Weeks", StatementDelay = 16,
                SettlementDelayUnit = "Weeks", SettlementDelay = 4 });
        Assert.Equal(monthly.ToArray(), weekly.ToArray());
        if (frequency == "Quarterly")
            Assert.Equal(new DateOnly(2026, 8, 31), weekly[0].ExpectedSettlementDate);
    }

    [Theory]
    [InlineData(0, "2026-01-31")]
    [InlineData(1, "2026-02-07")]
    [InlineData(3, "2026-02-21")]
    [InlineData(4, "2026-02-28")]
    [InlineData(5, "2026-03-07")]
    [InlineData(8, "2026-03-31")]
    [InlineData(9, "2026-04-07")]
    [InlineData(1200, "2051-01-31")]
    public void WholeGroupsOfFourWeeksUseMonthsThenRemainingWeeksUseDays(int weeks, string expected)
    {
        Assert.Equal(DateOnly.ParseExact(expected, "yyyy-MM-dd"),
            new StatementFrequencyCalculator().AddDelay(new(2026, 1, 31), "Weeks", weeks));
    }

    [Fact]
    public void DaysRemainCalendarDaysAndInvalidDelaysRemainRejected()
    {
        var dates = new StatementFrequencyCalculator();
        Assert.Equal(new DateOnly(2026, 8, 28), dates.AddDelay(new(2026, 7, 31), "Days", 28));
        Assert.Throws<PropCalculationException>(() => dates.AddDelay(new(2026, 1, 1), "Weeks", -1));
        Assert.Throws<PropCalculationException>(() => dates.AddDelay(DateOnly.MaxValue, "Weeks", 4));
        Assert.Throws<PropCalculationException>(() => dates.AddDelay(new(2026, 1, 1), "Weeks", int.MaxValue));
        Assert.Throws<PropCalculationException>(() => dates.AddDelay(new(2026, 1, 1), "Unknown", 1));
    }
}

public sealed partial class OutgoingRemittanceIntegrationTests
{
    [Fact]
    public async Task ProportionalWeekDelaysMatchMonthlyPreviewSavedScheduleAndReceiptSettlement()
    {
        var fo = Prop();
        var request = await PropRequest();
        request.InceptionDate = new(2026, 1, 1);
        request.ExpiryDate = new(2026, 12, 31);
        var created = await fo.Save(null, request, default);
        Assert.True(created.Succeeded, created.Error?.Message);
        var id = created.Value!.ContractId;
        var monthly = await fo.PreviewFrequency(id,
            new() { StatementDelay = 4, SettlementDelay = 1 }, default);
        Assert.True(monthly.Succeeded, monthly.Error?.Message);
        var weeks = new PropFrequencyRequest
        {
            Version = created.Value.Details.Version,
            StatementDelayUnit = "Weeks", StatementDelay = 16,
            SettlementDelayUnit = "Weeks", SettlementDelay = 4
        };
        var preview = await fo.PreviewFrequency(id, weeks, default);
        Assert.True(preview.Succeeded, preview.Error?.Message);
        Assert.NotNull(preview.Value);
        Assert.Equal(monthly.Value!.ToArray(), preview.Value.ToArray());
        var saved = await fo.SaveFrequency(id, weeks, default);
        Assert.True(saved.Succeeded, saved.Error?.Message);
        var reopened = await fo.Get(id, default);
        Assert.True(reopened.Succeeded, reopened.Error?.Message);
        Assert.Equal("Weeks", reopened.Value!.Frequency!.SettlementDelayUnit);
        Assert.Equal(4, reopened.Value.Frequency.SettlementDelay);
        Assert.Equal(preview.Value.Select(p => (p.ExpectedStatementDate, p.ExpectedSettlementDate)),
            reopened.Value.Statements.Select(p => (p.ExpectedStatementDate, p.ExpectedSettlementDate)));
        var first = reopened.Value.Statements[0];
        var received = await Prop("Back Officer").SaveStatement(id, first.Id,
            new() { Version = reopened.Value.Details.Version, SaveDraft = false,
                ReceivingDate = new(2026, 7, 31), Entries = new() { ["Premium"] = 1000 } }, default);
        Assert.True(received.Succeeded, received.Error?.Message);
        Assert.Equal(new DateOnly(2026, 8, 31), received.Value!.Statements[0].ExpectedSettlementDate);
    }
}
