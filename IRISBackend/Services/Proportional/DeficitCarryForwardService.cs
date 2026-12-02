using IRISBackend.Models;
namespace IRISBackend.Services;
public sealed class DeficitCarryForwardService
{
 public IReadOnlyList<PropDeficit> Available(IEnumerable<PropDeficit> records,DateOnly asOf,bool isAt100Percent)
 {
  return records.Where(d=>d.OriginPeriodEnd<asOf&&d.RemainingAmount>0&&d.Status!="Expired"&&d.IsAt100Percent==isAt100Percent&&(!d.ExpiresOn.HasValue||d.ExpiresOn>asOf)).OrderBy(d=>d.OriginPeriodEnd).ThenBy(d=>d.Id).ToArray();
 }
 public void Expire(IEnumerable<PropDeficit> records,DateOnly asOf,string user,DateTime now)
 {foreach(var d in records.Where(d=>d.RemainingAmount>0&&d.ExpiresOn.HasValue&&d.ExpiresOn<=asOf)){d.Status="Expired";d.UpdatedAt=now;d.UpdatedBy=user;}}
 public IReadOnlyList<PropDeficitUse> Consume(IEnumerable<PropDeficit> records,decimal amount,PropStatement statement,string user,DateTime now)
 {
  if(amount<0)throw new PropCalculationException("Deficit consumption cannot be negative.");var uses=new List<PropDeficitUse>();
  foreach(var d in Available(records,statement.PeriodEnd,statement.IsAt100Percent))
  {if(amount==0)break;var used=Math.Min(amount,d.RemainingAmount);d.RemainingAmount-=used;d.ConsumedAmount+=used;d.Status=d.RemainingAmount==0?"Used":"PartiallyUsed";d.UpdatedAt=now;d.UpdatedBy=user;var entry=new PropDeficitUse{Deficit=d,Statement=statement,Amount=used,CreatedAt=now,CreatedBy=user};d.Uses.Add(entry);uses.Add(entry);amount-=used;}
  if(amount>0)throw new PropCalculationException("Deficit consumption exceeds available balances.");return uses;
 }
 private static DateOnly Expiry(DateOnly date,int years){try{return date.AddYears(years);}catch(ArgumentOutOfRangeException){throw new PropCalculationException("Deficit expiry exceeds the supported calendar.");}}
 public PropDeficit Create(decimal amount,PropStatement statement,int? years,bool unlimited,string user,DateTime now)
 {
  if(amount<=0||(!unlimited&&years is null or <=0))throw new PropCalculationException("A deficit needs a positive amount and a carry-forward period.");
  return new(){Terms=statement.Terms,OriginStatement=statement,OriginPeriodStart=statement.PeriodStart,OriginPeriodEnd=statement.PeriodEnd,OriginalAmount=amount,RemainingAmount=amount,IsAt100Percent=statement.IsAt100Percent,ExpiresOn=unlimited?null:Expiry(statement.PeriodEnd,years!.Value),CreatedAt=now,CreatedBy=user};
 }
}
