using IRISBackend.DTOs;
namespace IRISBackend.Services;
public sealed class PropCalculationException(string message):Exception(message);
public static class ProportionalCalculations
{
 public static decimal Round(decimal n,int p)=>decimal.Round(n,Math.Clamp(p,0,4),MidpointRounding.AwayFromZero);
 public static decimal? Percent(decimal? n,decimal? rate,int p)=>n.HasValue&&rate.HasValue?Round(n.Value*rate.Value/100m,p):null;
 public static PropFinancialSummary Summary(PropContractRequest r,int precision)
 {
  var capacity=r.Kind=="Surplus"?(r.CedentRetention.HasValue&&r.MaximumCession.HasValue?r.CedentRetention+r.MaximumCession:null):r.Capacity;
  var commission=Percent(r.Epi,r.StartingCommissionPct,precision);var brokerage=Percent(r.Epi,2.5m,precision);
  return new(capacity,r.Kind=="QuotaShare"?Percent(capacity,r.RetentionPct,precision):r.CedentRetention,r.Kind=="QuotaShare"?Percent(capacity,r.CessionPct,precision):r.MaximumCession,commission,brokerage,r.Epi.HasValue&&commission.HasValue?r.Epi-commission-brokerage:null,r.Kind=="QuotaShare"&&r.RetentionPct.HasValue&&r.CessionPct.HasValue?r.RetentionPct+r.CessionPct==100m:null);
 }
}
public sealed class StatementFrequencyCalculator
{
 public DateOnly AddDelay(DateOnly date,string unit,int count)
 {
  if(count<0)throw new PropCalculationException("Delay cannot be negative.");
  try{return unit switch {"Months"=>date.AddMonths(count),"Weeks"=>date.AddDays(checked(count*7)),"Days"=>date.AddDays(count),_=>throw new PropCalculationException("Unknown delay unit.")};}
  catch(ArgumentOutOfRangeException){throw new PropCalculationException("Expected dates exceed the supported calendar.");}
  catch(OverflowException){throw new PropCalculationException("Delay exceeds the supported range.");}
 }
 public IReadOnlyList<PropPeriodDto> Generate(DateOnly start,DateOnly end,PropFrequencyRequest r)
 {
  if(end<start)throw new PropCalculationException("Expiry must be on or after inception.");
  var months=r.Frequency switch{"Quarterly"=>3,"HalfYearly"=>6,_=>throw new PropCalculationException("Select Quarterly or HalfYearly.")};
  var result=new List<PropPeriodDto>();var periodStart=start;
  for(var i=1;periodStart<=end;i++)
  {
   if(i>400)throw new PropCalculationException("This treaty would create more than 400 statement periods.");
   DateOnly next;try{next=start.AddMonths(checked(i*months));}catch(ArgumentOutOfRangeException){next=DateOnly.MaxValue;}
   var periodEnd=next==DateOnly.MaxValue?end:(next.AddDays(-1)<end?next.AddDays(-1):end);
   var expected=AddDelay(periodEnd,r.StatementDelayUnit,r.StatementDelay);
   result.Add(new(i,periodStart,periodEnd,expected,AddDelay(expected,r.SettlementDelayUnit,r.SettlementDelay)));
   if(periodEnd==end)break;periodStart=next;
  }return result;
 }
}
