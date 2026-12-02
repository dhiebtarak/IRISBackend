using IRISBackend.DTOs;
namespace IRISBackend.Services;
public sealed class SlidingScaleCommissionCalculator
{
 public CommissionBreakdown Calculate(decimal premium,decimal actualLossRatio,decimal minCommission,decimal maxCommission,decimal minLossRatio,decimal maxLossRatio,int precision)
 {
  if(maxLossRatio<=minLossRatio||maxCommission<minCommission||minCommission<0||maxCommission>100)throw new PropCalculationException("Invalid sliding-scale commission ranges.");
  var rule=actualLossRatio<=minLossRatio?"MinimumLossRatioBoundary":actualLossRatio>=maxLossRatio?"MaximumLossRatioBoundary":"Interpolation";
  var rate=actualLossRatio<=minLossRatio?maxCommission:actualLossRatio>=maxLossRatio?minCommission:maxCommission-(actualLossRatio-minLossRatio)/(maxLossRatio-minLossRatio)*(maxCommission-minCommission);
  rate=decimal.Round(rate,8,MidpointRounding.AwayFromZero);
  return new(premium,actualLossRatio,rate,ProportionalCalculations.Round(premium*rate/100m,precision),rule);
 }
}
