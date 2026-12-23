using IRISBackend.DTOs;
namespace IRISBackend.Services;
public sealed class ReinsurerClosingCalculationService
{
 public ReinsurerClosingBreakdown Calculate(decimal amountAt100,decimal sharePct,decimal brokeragePct,decimal otherDeductions,int precision,bool applyOtherDeductions=false)
 {
  if(sharePct is <0 or >100||brokeragePct is <0 or >100||otherDeductions<0)throw new PropCalculationException("Invalid closing share or deductions.");
  var signed=ProportionalCalculations.Round(amountAt100*sharePct/100m,precision);var brokerage=ProportionalCalculations.Round(signed*brokeragePct/100m,precision);var deductions=brokerage+(applyOtherDeductions?otherDeductions:0m);
  return new(signed,brokeragePct,brokerage,otherDeductions,deductions,signed-deductions);
 }
}
