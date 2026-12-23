using IRISBackend.DTOs;using IRISBackend.Models;
namespace IRISBackend.Services;
public sealed class StatementCalculationService(SlidingScaleCommissionCalculator sliding,ProfitCommissionCalculator profit,ReserveCalculationService reserves,DeficitCarryForwardService deficits)
{
 public static readonly PropStatementItem[] Items=[new("Premium","Premium","Credit"),new("PremiumPortfolioEntry","Premium portfolio entry","Credit"),new("PremiumReserveReleased","Premium reserve released","Credit"),new("LossReserveReleased","Loss reserve released","Credit"),new("InterestOnReserve","Interest on reserve","Credit"),new("LossPortfolioWithdrawal","Loss portfolio withdrawal","Credit"),new("LossPortfolioEntry","Loss portfolio entry","Debit"),new("Commission","Commission","Debit"),new("OverridingCommission","Overriding commission","Debit"),new("Tax","Tax","Debit"),new("PaidLosses","Paid losses","Debit"),new("PremiumReserveRetained","Premium reserve retained","Debit"),new("LossReserveRetained","Loss reserve retained","Debit"),new("PremiumPortfolioWithdrawal","Premium portfolio withdrawal","Debit"),new("ProfitCommission","Profit commission","Debit")];
 public (decimal Credit,decimal Debit,decimal Balance,decimal? Share) Totals(IReadOnlyDictionary<string,decimal> entries,bool at100,decimal? sharePct,int precision)
 {
  decimal credit=0,debit=0;foreach(var item in Items){var value=entries.GetValueOrDefault(item.Code);if((item.Side=="Credit"&&value>=0)||(item.Side=="Debit"&&value<0))credit+=Math.Abs(value);else debit+=Math.Abs(value);}credit=ProportionalCalculations.Round(credit,precision);debit=ProportionalCalculations.Round(debit,precision);var balance=credit-debit;return(credit,debit,balance,at100?ProportionalCalculations.Percent(balance,sharePct,precision):balance);
 }
 public StatementCalculationResult Calculate(Contract c,PropStatement statement,PropStatementRequest input)
 {
  var t=c.ContractTreatyProp;var precision=Math.Clamp(c.IdCurrencyNavigation?.DecimalPlaces??2,0,4);var pending=new List<string>();
  StatementEntryBreakdowns.Normalize(input,precision);
  StatementEntryShareConverter.Normalize(c,input,precision);
  StatementEntryBreakdowns.Normalize(input,precision);
  var amounts=Items.ToDictionary(i=>i.Code,i=>ProportionalCalculations.Round(input.Entries.GetValueOrDefault(i.Code)??0m,precision));
  var manual=input.ManualOverrides.ToHashSet(StringComparer.Ordinal);void Apply(string code,decimal value){if(!manual.Contains(code))amounts[code]=value;}
  var premiumBase=t.PremiumBase=="EarnedPremium"?input.EarnedPremium:amounts["Premium"];
  decimal? lossBase=t.LossRatioBase switch{"PaidLosses"=>amounts["PaidLosses"],"IncurredLosses"=>input.IncurredLosses,"OutstandingClaims"=>input.OutstandingClaims,_=>null};
  var lossRatio=input.ActualLossRatioPct??(premiumBase is not null and not 0&&lossBase.HasValue?lossBase/premiumBase*100m:null);
  CommissionBreakdown? commission=null;
  if(premiumBase.HasValue)
  {
   if(t.SlidingScaleApplicable)
   {if(lossRatio.HasValue&&t.CommissionMinPct.HasValue&&t.CommissionMaxPct.HasValue&&t.LossRatioMinPct.HasValue&&t.LossRatioMaxPct.HasValue)commission=sliding.Calculate(premiumBase.Value,lossRatio.Value,t.CommissionMinPct.Value,t.CommissionMaxPct.Value,t.LossRatioMinPct.Value,t.LossRatioMaxPct.Value,precision);else pending.Add("Sliding commission requires the configured premium base, actual loss ratio and ranges.");}
   else if(t.CommissionPct.HasValue)commission=new(premiumBase.Value,lossRatio??0,t.CommissionPct.Value,ProportionalCalculations.Round(premiumBase.Value*t.CommissionPct.Value/100m,precision),"Fixed");
  }else pending.Add("Enter the configured earned-premium base to calculate commission and reserves.");
  if(commission is not null)Apply("Commission",commission.Amount);
  var reserveResults=new List<ReserveBreakdown>();
  foreach(var config in t.Reserves)
  {
   decimal? basis=config.Kind=="Premium"?premiumBase:t.ClaimReserveBase switch{"PaidLosses"=>amounts["PaidLosses"],"IncurredLosses"=>input.IncurredLosses,"OutstandingClaims"=>input.OutstandingClaims,_=>null};
   var code=config.Kind=="Premium"?"PremiumReserveRetained":"LossReserveRetained";var computed=basis.HasValue&&config.RatePct.HasValue?reserves.Retain(basis.Value,config.RatePct.Value,precision):(decimal?)null;
   if(computed.HasValue)Apply(code,computed.Value);else if(config.RatePct is >0)pending.Add("Select and enter the "+config.Kind+" reserve base or explicitly override the retained amount.");
   reserveResults.Add(new(config.Kind,basis,config.RatePct,computed,amounts[code],manual.Contains(code)?"ManuallyOverridden":"Calculated"));
  }
  if(t.Statements.SelectMany(s=>s.Retentions).Any(r=>r.IsAt100Percent!=input.IsAt100Percent&&r.OriginalAmount>r.ReleasedAmount)||t.Deficits.Any(d=>d.RemainingAmount>0&&d.Status!="Expired"&&d.IsAt100Percent!=input.IsAt100Percent))throw new PropCalculationException("Use the existing reserve/deficit accounting basis until outstanding ledger balances are resolved.");
  var reserveStatement=new PropStatement{Id=statement.Id,Number=statement.Number,PeriodStart=statement.PeriodStart,PeriodEnd=statement.PeriodEnd,IsAt100Percent=input.IsAt100Percent};
  var retained=t.Statements.SelectMany(s=>s.Retentions).Where(r=>reserves.IsDue(r,reserveStatement)).ToArray();
  Apply("PremiumReserveReleased",retained.Where(r=>r.Kind=="Premium").Sum(reserves.Remaining));Apply("LossReserveReleased",retained.Where(r=>r.Kind=="Claim").Sum(reserves.Remaining));
  var premiumConfig=t.Reserves.SingleOrDefault(r=>r.Kind=="Premium");
  var releasedPremium=amounts["PremiumReserveReleased"];
  var reserveInterest=reserves.StatementInterest(releasedPremium,premiumConfig?.InterestPct,premiumConfig?.TaxPct,precision);
  var exact=reserveInterest.HasValue;var interest=reserveInterest?.Interest??0m;var tax=reserveInterest?.Tax??0m;
  if(exact){Apply("InterestOnReserve",interest);Apply("Tax",tax);}
  else if(releasedPremium!=0)pending.Add("Configure premium reserve interest and tax rates, or enter manual interest and tax amounts.");
  ProfitBreakdown? pc=null;var pcLossRatio=lossRatio;
  if(t.PcApplicable)
  {
   var periodMonths=(int)(t.PcCalculationPeriod??0);var elapsed=(statement.PeriodEnd.Year-c.InceptionDate!.Value.Year)*12+statement.PeriodEnd.Month-c.InceptionDate.Value.Month+1;
   var atBoundary=periodMonths>0&&(elapsed%periodMonths==0||statement.PeriodEnd==c.ExpiryDate);
   if(atBoundary&&input.EarnedPremium.HasValue&&input.IncurredLosses.HasValue&&premiumBase.HasValue&&lossRatio.HasValue&&t.PcPct.HasValue&&t.PcLossRatioMax.HasValue)
   {
    var periodStart=c.InceptionDate.Value.AddMonths(Math.Max(0,((elapsed-1)/periodMonths)*periodMonths));
    var prior=t.Statements.Where(s=>s.Id!=statement.Id&&s.PeriodStart>=periodStart&&(s.PeriodEnd<statement.PeriodEnd||s.PeriodEnd==statement.PeriodEnd&&s.Number<statement.Number)).ToArray();
    if(prior.Any(s=>s.Status is not "Submitted" and not "Closed"))pending.Add("Profit commission requires every preceding statement in its calculation period to be submitted.");
    else
    {
    var earlier=prior.Select(s=>string.IsNullOrEmpty(s.CalculationInputs)?null:System.Text.Json.JsonSerializer.Deserialize<PropStatementRequest>(s.CalculationInputs)).Where(i=>i is not null).ToArray();
    if(prior.Any(s=>s.IsAt100Percent!=input.IsAt100Percent))throw new PropCalculationException("A profit calculation period cannot mix 100% and share-level statement bases.");
    var earned=input.EarnedPremium.Value+earlier.Sum(i=>i!.EarnedPremium??0);var incurred=input.IncurredLosses.Value+earlier.Sum(i=>i!.IncurredLosses??0);var ordinary=amounts["Commission"]+prior.Sum(s=>s.Entries.SingleOrDefault(e=>e.Code=="Commission")?.Amount??0);
    var managementBase=premiumBase.Value+earlier.Sum(i=>t.PremiumBase=="EarnedPremium"?i!.EarnedPremium??0:i!.Entries.GetValueOrDefault("Premium")??0);
    var available=deficits.Available(t.Deficits,statement.PeriodEnd,input.IsAt100Percent).Sum(d=>d.RemainingAmount);
    var aggregateLoss=t.LossRatioBase switch {"PaidLosses"=>amounts["PaidLosses"]+earlier.Sum(i=>i!.Entries.GetValueOrDefault("PaidLosses")??0),"IncurredLosses"=>incurred,"OutstandingClaims"=>input.OutstandingClaims+earlier.Sum(i=>i!.OutstandingClaims??0),_=>null};
    var periodRatio=aggregateLoss.HasValue&&managementBase!=0?aggregateLoss.Value/managementBase*100m:lossRatio.Value;
    pcLossRatio=periodRatio;pc=profit.Calculate(earned,incurred,ordinary,managementBase,t.PcExpenseLoading??0,(input.OtherConfirmedExpenses??0)+earlier.Sum(i=>i!.OtherConfirmedExpenses??0),available,t.PcPct.Value,periodRatio,t.PcLossRatioMax.Value,precision);Apply("ProfitCommission",pc.Amount);
    }
   }
   else if(!atBoundary)Apply("ProfitCommission",0);
   else pending.Add("Profit commission requires earned premium, incurred losses, actual loss ratio and the configured bases for the calculation period.");
   if(pcLossRatio.HasValue&&t.PcLossRatioMax.HasValue&&pcLossRatio>t.PcLossRatioMax&&amounts["ProfitCommission"]!=0)throw new PropCalculationException("No profit commission applies above the configured maximum loss ratio.");
  }
  if(amounts["ProfitCommission"]<0)throw new PropCalculationException("Profit commission cannot be negative.");
  var basisName=input.ApplyShareToEntries.HasValue?"Signed":t.ShareBasis is "Written"?"Written":"Signed";var share=basisName=="Written"?c.WrittenSharePctCedent:c.SignedSharePctCedent;
  var totals=Totals(amounts,input.ApplyShareToEntries.HasValue?false:input.IsAt100Percent,share,precision);
  return new(amounts,totals.Credit,totals.Debit,totals.Balance,totals.Share,basisName,share,input.IsAt100Percent,commission,pc,reserveResults,exact?interest:null,exact?tax:null,pending,input.ApplyShareToEntries,input.EntriesAreAtShare,input);
 }
}
