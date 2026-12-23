using IRISBackend.DTOs;
namespace IRISBackend.Services;
public sealed class ProfitCommissionCalculator
{
 public ProfitBreakdown Calculate(decimal earnedPremium,decimal incurredLosses,decimal ordinaryCommission,decimal managementBase,decimal managementPct,decimal otherExpenses,decimal deficitAvailable,decimal ratePct,decimal lossRatio,decimal maximumLossRatio,int precision)
 {
  if(ratePct is <0 or >100||managementPct is <0 or >100||deficitAvailable<0)throw new PropCalculationException("Invalid profit commission inputs.");
  var management=ProportionalCalculations.Round(managementBase*managementPct/100m,precision);
  var before=earnedPremium-incurredLosses-ordinaryCommission-management-otherExpenses;
  var used=Math.Min(Math.Max(0,before),deficitAvailable);var adjusted=before-deficitAvailable;
  var amount=lossRatio>maximumLossRatio?0:ProportionalCalculations.Round(Math.Max(0,adjusted)*ratePct/100m,precision);
  return new(earnedPremium,incurredLosses,ordinaryCommission,management,otherExpenses,used,adjusted,ratePct,amount,Math.Max(0,-before),lossRatio>maximumLossRatio?"AboveMaximumLossRatio":"TechnicalResult",deficitAvailable,before);
 }
}
