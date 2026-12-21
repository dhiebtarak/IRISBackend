using IRISBackend.Models;
namespace IRISBackend.Services;
public sealed class ReserveCalculationService
{
 public decimal Retain(decimal amount,decimal ratePct,int precision)
 {if(ratePct is <0 or >100)throw new PropCalculationException("Reserve percentage must be between 0 and 100.");return ProportionalCalculations.Round(amount*ratePct/100m,precision);}
 public (decimal Interest,decimal Tax)? StatementInterest(decimal released,decimal? rate,decimal? taxRate,int precision)
 {
  if(released==0)return(0m,0m);
  if(!rate.HasValue)return null;
  var interest=ProportionalCalculations.Round(released*rate.Value/100m,precision);
  return(interest,ProportionalCalculations.Round(interest*(taxRate??0m)/100m,precision));
 }
 public decimal Remaining(PropRetainedReserve r)=>r.OriginalAmount-r.ReleasedAmount;
 public bool IsDue(PropRetainedReserve r,PropStatement current)=>r.StatementId!=current.Id&&r.IsAt100Percent==current.IsAt100Percent&&Remaining(r)>0&&((r.DueStatementNumber.HasValue&&current.Number>=r.DueStatementNumber)||(r.DuePeriodStart.HasValue&&current.PeriodStart>=r.DuePeriodStart));
 public (decimal Interest,decimal Tax)? Interest(decimal reserve,decimal? annualRate,decimal? taxRate,DateOnly? start,DateOnly? end,int precision)
 {
  if(!start.HasValue||!end.HasValue||!annualRate.HasValue)return null;
  if(end<start)throw new PropCalculationException("Reserve release date cannot precede retention date.");
  var interest=ProportionalCalculations.Round(reserve*annualRate.Value/100m*(end.Value.DayNumber-start.Value.DayNumber)/365m,precision);
  return (interest,ProportionalCalculations.Round(interest*(taxRate??0m)/100m,precision));
 }
 public IReadOnlyList<PropReserveRelease> Release(IEnumerable<PropRetainedReserve> source,string kind,decimal amount,PropStatement current,DateOnly? releaseDate,string user,DateTime now,int precision)
 {
  if(amount<0)throw new PropCalculationException("Reserve release cannot be negative.");var rows=source.Where(r=>r.Kind==kind&&IsDue(r,current)).OrderBy(r=>r.Statement.Number).ThenBy(r=>r.Id).ToArray();
  if(amount>rows.Sum(Remaining))throw new PropCalculationException("Reserve release exceeds the remaining eligible retained amount.");
  var releases=new List<PropReserveRelease>();foreach(var r in rows){if(amount==0)break;var used=Math.Min(amount,Remaining(r));var interest=Interest(used,r.InterestPct,r.TaxPct,r.RetainedOn,releaseDate,precision);var row=new PropReserveRelease{Statement=current,Retention=r,Amount=used,InterestAmount=interest?.Interest??0,TaxAmount=interest?.Tax??0,ValueSource=interest.HasValue?"Calculated":"Manual",CreatedAt=now,CreatedBy=user};r.ReleasedAmount+=used;r.Status=Remaining(r)==0?"Released":"PartiallyReleased";r.UpdatedAt=now;r.UpdatedBy=user;r.Releases.Add(row);releases.Add(row);amount-=used;}return releases;
 }
}
