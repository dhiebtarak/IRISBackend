using IRISBackend.DTOs;
using IRISBackend.Models;
namespace IRISBackend.Services;
/// <summary>Read-only full-treaty share projection; never rewrites contractual or statement values.</summary>
public static class ProportionalPanelOverviewCalculator
{
 public static PropPanelOverviewDto Calculate(PropContractRequest terms,ContractPanel panel,IEnumerable<PropStatement> statements,int precision)
 {
  var basis=terms.ShareBasis=="Written"?"Written":"Signed";
  var share=basis=="Written"?panel.WrittenSharePct:panel.SignedSharePct;
  decimal? Part(decimal? value)=>ProportionalCalculations.Percent(value,share,precision);
  var original=ProportionalCalculations.Summary(terms,precision);
  var epi=Part(terms.Epi);var commission=ProportionalCalculations.Percent(epi,terms.StartingCommissionPct,precision);var brokerage=ProportionalCalculations.Percent(epi,panel.BrokeragePct,precision);
  var other=ProportionalCalculations.Percent(epi,panel.OtherDeductionsPercentage??0,precision);
  var net=epi.HasValue&&commission.HasValue&&brokerage.HasValue?epi-commission-brokerage-other:null;
  var financials=new PropFinancialSummary(Part(original.Capacity),Part(original.RetentionAmount),Part(original.CessionAmount),commission,brokerage,net,original.PercentagesTotalValid);
  var amounts=statements.Select(s=>{
   var pct=s.AppliedShareBasis=="Written"?panel.WrittenSharePct:panel.SignedSharePct;
   decimal? at100=s.AmountAt100Percent??(s.IsAt100Percent?s.Balance:s.AppliedSharePct is >0?s.Balance*100m/s.AppliedSharePct.Value:null);
   return new PropPanelStatementAmount(s.Id,s.Status=="NotReceived"?null:ProportionalCalculations.Percent(at100,pct,precision));
  }).ToArray();
  return new(panel.IdPanel,basis,share,financials,epi,Part(terms.LimitOfLiability),Part(original.RetentionAmount),Part(original.CessionAmount),Part(terms.LimitCapacity),panel.BrokeragePct,other,amounts);
 }
}
