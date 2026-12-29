using IRISBackend.Services;using IRISBackend.DTOs;using IRISBackend.Models;using IRISBackend.Validators;using Xunit;
namespace IRISBackend.Tests;
public sealed class ProportionalCalculationTests
{
 [Fact]public void QuotaShareUsesPercentagePoints(){var r=new PropContractRequest{Capacity=5000000,RetentionPct=25,CessionPct=75,Epi=2000000,StartingCommissionPct=30};var s=ProportionalCalculations.Summary(r,3);Assert.Equal(1250000m,s.RetentionAmount);Assert.Equal(3750000m,s.CessionAmount);Assert.Equal(1350000m,s.NetPremium);}
 [Fact]public void QuotaShareValidatesOneHundredAndAllowsIncompleteDraft(){var v=new PropContractRequestValidator();Assert.True(v.Validate(new PropContractRequest()).IsValid);var r=new PropContractRequest{SaveDraft=false,Capacity=5000000,RetentionPct=25,CessionPct=70};Assert.Contains(v.Validate(r).Errors,e=>e.ErrorMessage.Contains("100%"));}
 [Theory][InlineData(0)][InlineData(50)][InlineData(100)]
 public void SurplusMaximumCessionUsesRetentionTimesLinesIndependentlyOfCoinsurance(decimal coinsurance){var r=new PropContractRequest{Kind="Surplus",CedentRetention=500000,MaximumCession=null,NumberOfSurplusLines=9,CoInsurancePct=coinsurance,LimitCapacity=999};var result=ProportionalCalculations.Summary(r,3);Assert.Equal(4500000m,result.CessionAmount);Assert.Equal(5000000m,result.Capacity);}
 [Fact]public void IncompleteSurplusDraftDoesNotInventMaximumCession(){Assert.Null(ProportionalCalculations.Summary(new(){Kind="Surplus",CedentRetention=500000},3).CessionAmount);Assert.Equal(0m,ProportionalCalculations.SurplusMaximumCession(new(){CedentRetention=0,NumberOfSurplusLines=9},3));}

 [Theory][InlineData(20,35,"MinimumLossRatioBoundary")][InlineData(80,15,"MaximumLossRatioBoundary")][InlineData(50,25,"Interpolation")]
 public void SlidingScaleBoundariesAndInterpolation(decimal ratio,decimal rate,string rule){var r=new SlidingScaleCommissionCalculator().Calculate(100000,ratio,15,35,20,80,3);Assert.Equal(rate,r.AppliedRatePct);Assert.Equal(1000*rate,r.Amount);Assert.Equal(rule,r.Rule);}
 [Fact]public void SlidingScaleRejectsInvalidRanges(){var c=new SlidingScaleCommissionCalculator();Assert.Throws<PropCalculationException>(()=>c.Calculate(100,20,30,10,10,10,2));}
 [Fact]public void PeriodDatesPreserveMonthEndsAndCapShortMonths(){var c=new StatementFrequencyCalculator();Assert.Equal(new DateOnly(2028,2,29),c.AddDelay(new(2027,12,31),"Months",2));var rows=c.Generate(new(2027,1,1),new(2027,12,31),new(){StatementDelay=2,SettlementDelay=1});Assert.Equal(4,rows.Count);Assert.Equal(new DateOnly(2027,3,31),rows[0].PeriodEnd);Assert.Equal(new DateOnly(2027,5,31),rows[0].ExpectedStatementDate);Assert.Equal(new DateOnly(2027,6,30),rows[0].ExpectedSettlementDate);Assert.Equal(new DateOnly(2027,6,15),c.AddDelay(new(2027,5,15),"Months",1));}
 [Fact]public void HalfYearlyAndPartialPeriodsAreAnchoredToInception(){var r=new StatementFrequencyCalculator().Generate(new(2027,2,10),new(2027,10,3),new(){Frequency="HalfYearly"});Assert.Equal(2,r.Count);Assert.Equal(new DateOnly(2027,8,9),r[0].PeriodEnd);Assert.Equal(new DateOnly(2027,8,10),r[1].PeriodStart);Assert.Equal(new DateOnly(2027,10,3),r[1].PeriodEnd);}
 private static StatementCalculationService Statements()=>new(new(),new(),new(),new());
 [Theory][InlineData(true,30000)][InlineData(false,150000)]public void StatementTotalsApplyShareOnlyWhenAt100(bool at100,decimal amount){var entries=new Dictionary<string,decimal>{{"Premium",300000},{"Commission",90000},{"Tax",3000},{"PaidLosses",12000},{"PremiumReserveRetained",45000}};var r=Statements().Totals(entries,at100,20,3);Assert.Equal(300000m,r.Credit);Assert.Equal(150000m,r.Debit);Assert.Equal(150000m,r.Balance);Assert.Equal(amount,r.Share);}
 [Fact]public void NegativeEntriesSwitchTheirAccountingSide(){var r=Statements().Totals(new Dictionary<string,decimal>{{"Premium",100},{"Commission",-20},{"Tax",5}},true,10,3);Assert.Equal(120m,r.Credit);Assert.Equal(5m,r.Debit);Assert.Equal(11.5m,r.Share);}
 [Theory][InlineData(100000,20000,10000,0,10000)][InlineData(100000,200000,10000,0,0)][InlineData(100000,20000,10000,90,0)]
 public void ProfitCommissionRespectsResultAndMaximumRatio(decimal earned,decimal losses,decimal commission,decimal ratio,decimal expected){var r=new ProfitCommissionCalculator().Calculate(earned,losses,commission,earned,20,0,0,20,ratio,80,3);Assert.Equal(expected,r.Amount);Assert.True(r.Amount>=0);}
 [Fact]public void ProfitAppliesDeficitBeforeCommission(){var r=new ProfitCommissionCalculator().Calculate(100000,20000,10000,100000,20,0,30000,20,20,80,3);Assert.Equal(30000m,r.DeficitApplied);Assert.Equal(20000m,r.AdjustedTechnicalResult);Assert.Equal(4000m,r.Amount);}
 [Fact]public void DeficitsAreConsumedOldestFirstAndKeepUnusedBalance(){var c=new DeficitCarryForwardService();var rows=new[]{new PropDeficit{Id=2,OriginPeriodEnd=new(2026,12,31),RemainingAmount=100,OriginalAmount=100,IsAt100Percent=true},new PropDeficit{Id=1,OriginPeriodEnd=new(2025,12,31),RemainingAmount=50,OriginalAmount=50,IsAt100Percent=true}};var s=new PropStatement{PeriodEnd=new(2027,12,31),IsAt100Percent=true};var uses=c.Consume(rows,80,s,"test",DateTime.UtcNow);Assert.Equal(2,uses.Count);Assert.Equal("Used",rows[1].Status);Assert.Equal(70m,rows[0].RemainingAmount);Assert.Equal("PartiallyUsed",rows[0].Status);}
 [Fact]public void DeficitsExpireButUnlimitedRecordsRemain(){var c=new DeficitCarryForwardService();var s=new PropStatement{Terms=new(),PeriodStart=new(2026,1,1),PeriodEnd=new(2026,12,31)};var fixedYear=c.Create(100,s,1,false,"u",DateTime.UtcNow);var unlimited=c.Create(100,s,null,true,"u",DateTime.UtcNow);c.Expire(new[]{fixedYear,unlimited},new(2027,12,31),"u",DateTime.UtcNow);Assert.Equal("Expired",fixedYear.Status);Assert.Equal("Available",unlimited.Status);Assert.Null(unlimited.ExpiresOn);Assert.Equal(100m,fixedYear.RemainingAmount);}
 [Fact]public void ReserveRetentionFullPartialReleaseAndOverRelease(){var c=new ReserveCalculationService();Assert.Equal(15000m,c.Retain(100000,15,3));Assert.Equal(10000m,c.Retain(20000,50,3));var origin=new PropStatement{Id=1,Number=1};var retained=new PropRetainedReserve{Id=1,Statement=origin,StatementId=1,Kind="Premium",OriginalAmount=100,IsAt100Percent=true,DueStatementNumber=2};var current=new PropStatement{Id=2,Number=2,IsAt100Percent=true};c.Release(new[]{retained},"Premium",40,current,null,"u",DateTime.UtcNow,3);Assert.Equal(60m,c.Remaining(retained));Assert.Throws<PropCalculationException>(()=>c.Release(new[]{retained},"Premium",61,current,null,"u",DateTime.UtcNow,3));c.Release(new[]{retained},"Premium",60,current,null,"u",DateTime.UtcNow,3);Assert.Equal("Released",retained.Status);Assert.Equal(2,retained.Releases.Count);}
 [Fact]public void ReserveInterestUsesActualDaysAndTax(){var c=new ReserveCalculationService();var r=c.Interest(10000,10,20,new(2027,1,1),new(2028,1,1),3);Assert.Equal(1000m,r!.Value.Interest);Assert.Equal(200m,r.Value.Tax);Assert.Null(c.Interest(10000,10,20,null,new(2028,1,1),3));}
 [Fact]public void ClosingAppliesBrokerageAndStoresOtherDeductionsSeparately(){var r=new ReinsurerClosingCalculationService().Calculate(400000,40,2.5m,300,3);Assert.Equal(160000m,r.PremiumSignedLine);Assert.Equal(4000m,r.BrokerageAmount);Assert.Equal(300m,r.OtherDeductions);Assert.Equal(4000m,r.TotalDeductions);Assert.Equal(156000m,r.NetPayable);}
 [Fact]public void ClosingTotalsEqualTheSumOfPanelRows(){var c=new ReinsurerClosingCalculationService();var rows=new[]{c.Calculate(400000,40,2.5m,0,3),c.Calculate(400000,60,2.5m,0,3)};Assert.Equal(400000m,rows.Sum(r=>r.PremiumSignedLine));Assert.Equal(10000m,rows.Sum(r=>r.TotalDeductions));Assert.Equal(390000m,rows.Sum(r=>r.NetPayable));}

 [Fact]public void FinancialJsonAcceptsDecimalStringsAndReturnsExactStrings()
 {
  var options=new System.Text.Json.JsonSerializerOptions(System.Text.Json.JsonSerializerDefaults.Web);
  var request=System.Text.Json.JsonSerializer.Deserialize<PropStatementRequest>("""{"entries":{"Premium":"123456789.1234"},"earnedPremium":"12.3456"}""",options)!;
  Assert.Equal(123456789.1234m,request.Entries["Premium"]);Assert.Equal(12.3456m,request.EarnedPremium);using var saved=System.Text.Json.JsonDocument.Parse(System.Text.Json.JsonSerializer.Serialize(request,options));Assert.Equal(System.Text.Json.JsonValueKind.String,saved.RootElement.GetProperty("earnedPremium").ValueKind);Assert.Equal(System.Text.Json.JsonValueKind.String,saved.RootElement.GetProperty("entries").GetProperty("Premium").ValueKind);
  var result=new ReinsurerClosingCalculationService().Calculate(1000,10,2.5m,8,3);var json=System.Text.Json.JsonSerializer.Serialize(result,options);using var doc=System.Text.Json.JsonDocument.Parse(json);Assert.Equal(System.Text.Json.JsonValueKind.String,doc.RootElement.GetProperty("netPayable").ValueKind);Assert.Equal(result,System.Text.Json.JsonSerializer.Deserialize<ReinsurerClosingBreakdown>(json,options));
 }

 [Fact]public void DeficitBreakdownShowsFullAdjustmentWithoutDuplicatingUnusedLedger()
 {var result=new ProfitCommissionCalculator().Calculate(100,0,0,100,0,0,200,20,0,100,3);Assert.Equal(-100,result.AdjustedTechnicalResult);Assert.Equal(100,result.DeficitApplied);Assert.Equal(200,result.AvailableCarriedForwardDeficit);Assert.Equal(0,result.NewDeficit);Assert.Equal(0,result.Amount);}

 [Fact]public void ProfitPeriodDoesNotTreatMissingStatementsAsZero()
 {
  var terms=new ContractTreatyProp{PcApplicable=true,PcPct=20,PcExpenseLoading=5,PcLossRatioMax=80,PcCalculationPeriod=12,PremiumBase="Premium"};var c=new Contract{ContractTreatyProp=terms,InceptionDate=new(2027,1,1),ExpiryDate=new(2027,12,31),SignedSharePctCedent=20};var missing=new PropStatement{Id=1,PeriodStart=new(2027,1,1),PeriodEnd=new(2027,3,31)};var current=new PropStatement{Id=4,PeriodStart=new(2027,10,1),PeriodEnd=new(2027,12,31)};terms.Statements.Add(missing);terms.Statements.Add(current);
  var result=Statements().Calculate(c,current,new(){EarnedPremium=1000,IncurredLosses=100,ActualLossRatioPct=10,Entries=new(){["Premium"]=1000}});Assert.Null(result.Profit);Assert.Contains(result.PendingRules,x=>x.Contains("preceding statement"));
 }

 [Fact]public void SlidingAmountUsesTheReturnedEightDecimalRate()
 {var result=new SlidingScaleCommissionCalculator().Calculate(1000000000000m,1,0,10,0,3,3);Assert.Equal(ProportionalCalculations.Round(result.PremiumBase*result.AppliedRatePct/100m,3),result.Amount);}
 [Fact]public void ProfitCommissionUsesConfiguredPeriodLossRatio()
 {
  var terms=new ContractTreatyProp{CommissionPct=0,PcApplicable=true,PcPct=20,PcExpenseLoading=0,PcLossRatioMax=80,PcCalculationPeriod=12,PremiumBase="Premium",LossRatioBase="IncurredLosses"};var c=new Contract{ContractTreatyProp=terms,InceptionDate=new(2027,1,1),ExpiryDate=new(2027,12,31),SignedSharePctCedent=20};var earlier=new PropStatement{Id=1,Status="Submitted",IsAt100Percent=true,PeriodStart=new(2027,1,1),PeriodEnd=new(2027,9,30),CalculationInputs=System.Text.Json.JsonSerializer.Serialize(new PropStatementRequest{EarnedPremium=1000,IncurredLosses=0,Entries=new(){["Premium"]=1000}})};var current=new PropStatement{Id=2,PeriodStart=new(2027,10,1),PeriodEnd=new(2027,12,31)};terms.Statements.Add(earlier);terms.Statements.Add(current);var result=Statements().Calculate(c,current,new(){EarnedPremium=1000,IncurredLosses=900,ActualLossRatioPct=90,Entries=new(){["Premium"]=1000}});Assert.Equal(220,result.Profit!.Amount);
 }

 [Fact]public void FutureDeficitsCannotBeAppliedToAnEarlierStatement()
 {var records=new[]{new PropDeficit{OriginPeriodEnd=new(2028,12,31),RemainingAmount=100,IsAt100Percent=true},new PropDeficit{OriginPeriodEnd=new(2026,12,31),RemainingAmount=50,IsAt100Percent=true}};var available=new DeficitCarryForwardService().Available(records,new(2027,12,31),true);Assert.Single(available);Assert.Equal(50,available[0].RemainingAmount);}

 [Fact]public void PanelOverviewUsesFullTreatySignedShareAndEnteredBrokerage()
 {var terms=new PropContractRequest{Capacity=5000000,RetentionPct=25,CessionPct=75,Epi=2000000,StartingCommissionPct=30,SignedSharePct=20,WrittenSharePct=25};var p=new ContractPanel{IdPanel=3,WrittenSharePct=25,SignedSharePct=20,BrokeragePct=5,OtherDeductionsPercentage=2};var result=ProportionalPanelOverviewCalculator.Calculate(terms,p,[new(){Id=5,Status="Submitted",IsAt100Percent=true,AmountAt100Percent=100000,AppliedShareBasis="Signed"}],3);Assert.Equal(1000000,result.Financials.Capacity);Assert.Equal(250000,result.Financials.RetentionAmount);Assert.Equal(750000,result.Financials.CessionAmount);Assert.Equal(400000,result.Epi);Assert.Equal(120000,result.Financials.StartingCommissionAmount);Assert.Equal(20000,result.Financials.BrokerageAmount);Assert.Equal(8000,result.OtherDeductions);Assert.Equal(252000,result.Financials.NetPremium);Assert.Equal(20000,result.Statements.Single().Amount);Assert.Equal(2000000,terms.Epi);}
 [Fact]public void TreatyPanelRecalculationPreservesUserBrokerage()
 {var p=new ContractPanel{WrittenSharePct=20,SignedSharePct=20,BrokeragePct=5,OtherDeductionsPercentage=2};var c=new Contract{GrossPremium=2000000,CedentCommission=30,SignedSharePctCedent=20,ContractTreatyProp=new(){Epi=2000000,Capacity=5000000,CommissionPct=30}};c.ContractPanels.Add(p);Assert.Empty(new PremiumCalculationService().RecalculatePanels(c,3));Assert.Equal(5,p.BrokeragePct);Assert.Equal(100000,p.BrokerageIrisAmount);Assert.Equal(1260000,p.NetPremium);p.BrokeragePct=null;Assert.Contains(new PremiumCalculationService().RecalculatePanels(c,3),e=>e.Contains("brokerage percentage"));Assert.Null(p.BrokeragePct);}

 [Fact]public void SurplusManualCessionIsPreservedWithoutLines(){var r=new PropContractRequest{Kind="Surplus",CedentRetention=500000,MaximumCession=7000000};var result=ProportionalCalculations.Summary(r,3);Assert.Equal(7000000m,result.CessionAmount);Assert.Equal(7500000m,result.Capacity);}
 [Fact]public void ProportionalShareRowsConvertOnceAndTotalsDoNotApplyShareAgain()
 {
  var c=new Contract{SignedSharePctCedent=20,WrittenSharePctCedent=25,ContractTreatyProp=new(){ShareBasis="Written",PremiumBase="Premium"},IdCurrencyNavigation=new(){DecimalPlaces=3}};
  var request=new PropStatementRequest{ApplyShareToEntries=true,Entries=new(){["Premium"]=10000,["LossPortfolioEntry"]=1000,["Tax"]=-100},ManualOverrides=["Tax"]};
  var calculator=Statements();var first=calculator.Calculate(c,new(){Number=1},request);
  Assert.Equal(2000m,first.Entries["Premium"]);Assert.Equal(200m,first.TotalDebit);Assert.Equal(1820m,first.Balance);Assert.Equal(first.Balance,first.ShareAmount);Assert.Equal("Signed",first.AppliedShareBasis);
  var repeated=calculator.Calculate(c,new(){Number=1},request);Assert.Equal(first.Entries["Premium"],repeated.Entries["Premium"]);Assert.True(request.EntriesAreAtShare);
  request.ApplyShareToEntries=false;var restored=calculator.Calculate(c,new(){Number=1},request);Assert.Equal(10000m,restored.Entries["Premium"]);Assert.Equal(9100m,restored.Balance);Assert.Equal(restored.Balance,restored.ShareAmount);
 }
 [Fact]public void ProportionalPremiumReleaseInterestUsesConfiguredStatementRates()
 {
  var prior=new PropStatement{Id=1,Number=1};
  prior.Retentions.Add(new(){Id=1,Statement=prior,StatementId=1,Kind="Premium",IsAt100Percent=true,OriginalAmount=10000,RetainedOn=new(2025,1,1),DueStatementNumber=2,InterestPct=10,TaxPct=20});
  prior.Retentions.Add(new(){Id=2,Statement=prior,StatementId=1,Kind="Claim",IsAt100Percent=true,OriginalAmount=5000,RetainedOn=new(2025,1,1),DueStatementNumber=2,InterestPct=90,TaxPct=90});
  var c=new Contract{SignedSharePctCedent=20,ContractTreatyProp=new(){PremiumBase="Premium"},IdCurrencyNavigation=new(){DecimalPlaces=3}};c.ContractTreatyProp.Statements.Add(prior);c.ContractTreatyProp.Reserves.Add(new(){Kind="Premium",InterestPct=10,TaxPct=20});
  var request=new PropStatementRequest{ApplyShareToEntries=false,ReceivingDate=new(2025,2,1),Entries=new(){["Premium"]=0}};
  var result=Statements().Calculate(c,new(){Id=2,Number=2},request);
  Assert.Equal(10000m,result.Entries["PremiumReserveReleased"]);Assert.Equal(1000m,result.InterestAmount);Assert.Equal(200m,result.TaxOnInterest);
  request.Entries["InterestOnReserve"]=12;request.ManualOverrides.Add("InterestOnReserve");Assert.Equal(12m,Statements().Calculate(c,new(){Id=2,Number=2},request).Entries["InterestOnReserve"]);
 }
 [Fact]public void ProportionalRowConversionRequiresPositiveSignedShare(){Assert.Throws<PropCalculationException>(()=>StatementEntryShareConverter.Normalize(new(){SignedSharePctCedent=0},new(){ApplyShareToEntries=true},3));}

 [Theory][InlineData("Retention")][InlineData("Cession")][InlineData("Lines")]
 public void ProportionalSurplusSolvesAnyMissingAttribute(string missing)
 {
  var request=new PropContractRequest{Kind="Surplus",CedentRetention=missing=="Retention"?null:500000,MaximumCession=missing=="Cession"?null:4500000,NumberOfSurplusLines=missing=="Lines"?null:9};
  var result=ProportionalCalculations.Summary(request,3);Assert.Equal(500000m,result.RetentionAmount);Assert.Equal(4500000m,result.CessionAmount);Assert.Equal(9,result.NumberOfSurplusLines);Assert.Equal(5000000m,result.Capacity);
 }
 [Fact]public void ProportionalSurplusInverseCalculationsRejectAmbiguityAndFractionalLines()
 {
  Assert.Throws<PropCalculationException>(()=>ProportionalCalculations.ResolveSurplus(new(){MaximumCession=100,NumberOfSurplusLines=0},3));
  Assert.Throws<PropCalculationException>(()=>ProportionalCalculations.ResolveSurplus(new(){CedentRetention=0,MaximumCession=100},3));
  Assert.Throws<PropCalculationException>(()=>ProportionalCalculations.ResolveSurplus(new(){CedentRetention=40,MaximumCession=100},3));
  var partial=ProportionalCalculations.ResolveSurplus(new(){CedentRetention=500000},3);Assert.Null(partial.Cession);Assert.Null(partial.Lines);
 }

 [Fact]public void ProportionalLossPortfolioSidesAreGroupedCreditsFirst()
 {
  var items=StatementCalculationService.Items;Assert.Equal("Debit",items.Single(x=>x.Code=="LossPortfolioEntry").Side);Assert.Equal("Credit",items.Single(x=>x.Code=="LossPortfolioWithdrawal").Side);
  var firstDebit=Array.FindIndex(items,x=>x.Side=="Debit");Assert.All(items.Take(firstDebit),x=>Assert.Equal("Credit",x.Side));Assert.All(items.Skip(firstDebit),x=>Assert.Equal("Debit",x.Side));
  var totals=Statements().Totals(new Dictionary<string,decimal>{{"LossPortfolioEntry",100},{"LossPortfolioWithdrawal",40}},false,4,3);Assert.Equal(40m,totals.Credit);Assert.Equal(100m,totals.Debit);Assert.Equal(-60m,totals.Balance);
 }
 [Fact]public void ProportionalStatementInterestAndTaxDoNotRequireDates()
 {
  var c=new Contract{ContractTreatyProp=new(){PremiumBase="Premium"},SignedSharePctCedent=4,IdCurrencyNavigation=new(){DecimalPlaces=3}};c.ContractTreatyProp.Reserves.Add(new(){Kind="Premium",InterestPct=5,TaxPct=20});
  var result=Statements().Calculate(c,new(){Number=1},new(){ApplyShareToEntries=false,Entries=new(){["PremiumReserveReleased"]=10000},ManualOverrides=["PremiumReserveReleased"]});
  Assert.Equal(500m,result.Entries["InterestOnReserve"]);Assert.Equal(100m,result.Entries["Tax"]);
 }
 [Fact]public void FourWeeksUsesTheSameCalendarMonthDelayAsOneMonth()
 {var dates=new StatementFrequencyCalculator();Assert.Equal(new DateOnly(2026,6,30),dates.AddDelay(new(2026,5,31),"Weeks",4));Assert.Equal(new DateOnly(2026,6,30),dates.AddDelay(new(2026,5,31),"Months",1));}

 [Fact]public void ProportionalRevisionKeepsDeficitRecordsAndPreviewRestoresTheirBalances()
 {
  var c=new Contract{ContractTreatyProp=new()};var statement=new PropStatement{Id=9,Status="Submitted",Terms=c.ContractTreatyProp};c.ContractTreatyProp.Statements.Add(statement);
  var deficit=new PropDeficit{Id=10,OriginStatementId=9,OriginalAmount=100,RemainingAmount=100,Status="Available"};c.ContractTreatyProp.Deficits.Add(deficit);
  var rewind=new StatementRevisionService.Rewind(c,statement);Assert.Contains(deficit,c.ContractTreatyProp.Deficits);Assert.Equal("Revised",deficit.Status);Assert.Equal(100m,deficit.OriginalAmount);Assert.Equal(0m,deficit.RemainingAmount);rewind.Restore();Assert.Equal(100m,deficit.RemainingAmount);Assert.Equal("Available",deficit.Status);
 }
 [Fact]public void ProportionalFourPercentRowsAreMultipliedOnce()
 {
  var c=new Contract{ContractTreatyProp=new(){PremiumBase="Premium"},SignedSharePctCedent=4};var request=new PropStatementRequest{ApplyShareToEntries=true,Entries=new(){["Premium"]=100000}};
  var result=Statements().Calculate(c,new(){Number=1},request);Assert.Equal(4000m,result.Entries["Premium"]);Assert.Equal(4000m,result.ShareAmount);
  request.ApplyShareToEntries=false;var full=Statements().Calculate(c,new(){Number=1},request);Assert.Equal(100000m,full.Entries["Premium"]);Assert.Equal(100000m,full.ShareAmount);
 }
}
