using IRISBackend.DTOs;
namespace IRISBackend.Services;
public sealed class PropCalculationException(string message):Exception(message);
public static class ProportionalCalculations
{
 public static decimal Round(decimal n,int p)=>decimal.Round(n,Math.Clamp(p,0,4),MidpointRounding.AwayFromZero);
 public static decimal? Percent(decimal? n,decimal? rate,int p)=>n.HasValue&&rate.HasValue?Round(n.Value*rate.Value/100m,p):null;
 public static decimal? QuotaShareRetention(PropContractRequest r)=>r.CessionPct is >=0 and <=100?100m-r.CessionPct:r.RetentionPct;
 public static decimal? SurplusMaximumCession(PropContractRequest r,int precision)
 {
  if(!r.CedentRetention.HasValue||!r.NumberOfSurplusLines.HasValue)return null;
  try{return Round(checked(r.CedentRetention.Value*r.NumberOfSurplusLines.Value),precision);}
  catch(OverflowException){throw new PropCalculationException("Maximum cession exceeds the supported amount range.");}
 }
 public static (decimal? Retention,decimal? Cession,int? Lines) ResolveSurplus(PropContractRequest r,int precision)
 {
  var retention=r.CedentRetention;var cession=r.MaximumCession;var lines=r.NumberOfSurplusLines;
  if(retention is <0||cession is <0||lines is <0)throw new PropCalculationException("Surplus values cannot be negative.");
  try
  {
   if(!cession.HasValue&&retention.HasValue&&lines.HasValue)cession=Round(checked(retention.Value*lines.Value),precision);
   else if(!retention.HasValue&&cession.HasValue&&lines.HasValue)
   {
    if(lines.Value==0)throw new PropCalculationException("Number of surplus lines must be greater than zero to calculate cedent retention.");
    retention=Round(cession.Value/lines.Value,precision);
   }
   else if(!lines.HasValue&&retention.HasValue&&cession.HasValue)
   {
    if(retention.Value==0)throw new PropCalculationException("Cedent retention must be greater than zero to calculate surplus lines.");
    var quotient=cession.Value/retention.Value;
    if(decimal.Truncate(quotient)!=quotient)throw new PropCalculationException("Maximum cession divided by cedent retention must give a whole number of surplus lines.");
    if(quotient>int.MaxValue)throw new PropCalculationException("The calculated number of surplus lines exceeds the supported range.");
    lines=(int)quotient;
   }
   if(retention.HasValue&&cession.HasValue&&checked(retention.Value+cession.Value)>99999999999999m)throw new PropCalculationException("Surplus treaty capacity exceeds the supported amount range.");
   return(retention,cession,lines);
  }
  catch(OverflowException){throw new PropCalculationException("Surplus values exceed the supported amount range.");}
 }
 public static PropFinancialSummary Summary(PropContractRequest r,int precision)
 {
  var resolved=r.Kind=="Surplus"?ResolveSurplus(r,precision):default;
  var maximumCession=resolved.Cession;
  var capacity=r.Kind=="Surplus"?resolved.Retention+maximumCession:r.Capacity;
  var commission=Percent(r.Epi,r.StartingCommissionPct,precision);var brokerage=Percent(r.Epi,2.5m,precision);
  return new(capacity,r.Kind=="QuotaShare"?Percent(capacity,QuotaShareRetention(r),precision):resolved.Retention,r.Kind=="QuotaShare"?Percent(capacity,r.CessionPct,precision):maximumCession,commission,brokerage,r.Epi.HasValue&&commission.HasValue?r.Epi-commission-brokerage:null,r.Kind=="QuotaShare"&&r.RetentionPct.HasValue&&r.CessionPct.HasValue?QuotaShareRetention(r)+r.CessionPct==100m:null,r.Kind=="Surplus"?r.MaximumCession.HasValue&&r.MaximumCession!=SurplusMaximumCession(r,precision):null,resolved.Lines);
 }
}
public sealed class StatementFrequencyCalculator
{
 public DateOnly AddDelay(DateOnly date,string unit,int count)
 {
  if(count<0)throw new PropCalculationException("Delay cannot be negative.");
  // Treaty delay convention: four weeks equal one calendar month; remaining weeks are seven days.
  try{return unit switch {"Months"=>date.AddMonths(count),"Weeks"=>date.AddMonths(count/4).AddDays((count%4)*7),"Days"=>date.AddDays(count),_=>throw new PropCalculationException("Unknown delay unit.")};}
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
