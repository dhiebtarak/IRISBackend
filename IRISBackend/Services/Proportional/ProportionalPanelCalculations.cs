using IRISBackend.Models;
namespace IRISBackend.Services;
public sealed partial class PremiumCalculationService
{
 private IReadOnlyList<string> RecalculateProportionalPanels(Contract c,int? precision)
 {
  var errors=ValidateContract(c).ToList();foreach(var p in c.ContractPanels)errors.AddRange(ValidatePanel(c,p));if(c.ContractPanels.Any(p=>!p.BrokeragePct.HasValue))errors.Add("Enter the brokerage percentage for each reinsurer.");if(errors.Count>0)return errors;
  var active=c.ContractPanels.Where(p=>!string.Equals(p.Status,"NotTakenUp",StringComparison.OrdinalIgnoreCase)&&!string.Equals(p.Status,"Not Taken Up",StringComparison.OrdinalIgnoreCase)).ToArray();
  if(active.Sum(p=>p.SignedSharePct??0)>c.SignedSharePctCedent)errors.Add("Reinsurer signed shares cannot exceed the contract signed share.");if(errors.Count>0)return errors;
  var t=c.ContractTreatyProp;var digits=Math.Clamp(precision??2,0,4);
  foreach(var p in c.ContractPanels){p.GrossPremium=t.Epi;p.Tsi=t.Capacity;p.CedentCommissionPct=t.CommissionPct;p.CedentCommissionAmount=ProportionalCalculations.Percent(t.Epi,t.CommissionPct??0,digits);p.BrokerageIrisAmount=ProportionalCalculations.Percent(t.Epi,p.BrokeragePct,digits);p.OtherDeductions=ProportionalCalculations.Percent(t.Epi,p.OtherDeductionsPercentage??0,digits);p.NetPremium=t.Epi-p.CedentCommissionAmount-p.BrokerageIrisAmount-p.OtherDeductions;}
  return errors;
 }
}
