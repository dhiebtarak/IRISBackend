using IRISBackend.DTOs;
using System.Globalization;
namespace IRISBackend.Services;
public static class XolLayerNormalizer
{
 public static void Normalize(XolLayerRequest layer, int currencyDecimalPlaces=4)
 {
  try
  {
   if (!layer.Cover.HasValue && layer.Capacity.HasValue && layer.Retention.HasValue) layer.Cover=layer.Capacity-layer.Retention;
   else if (!layer.Retention.HasValue && layer.Capacity.HasValue && layer.Cover.HasValue) layer.Retention=layer.Capacity-layer.Cover;
   if (layer.Cover.HasValue && layer.Retention.HasValue)
   {
    var total=layer.Cover.Value+layer.Retention.Value;
    if (total<0 || total>99999999999999m) throw new ArgumentException("Layer capacity exceeds supported financial storage.");
    layer.Capacity=total;
   }
   if (TryLoading(layer.Loading,out var loading))
   {
    if(!layer.Mdp.HasValue && layer.Epi.HasValue && layer.AdjustablePremiumRatePct.HasValue)
      layer.Mdp=decimal.Round(layer.Epi.Value*layer.AdjustablePremiumRatePct.Value/100m*loading,4,MidpointRounding.AwayFromZero);
    else if(!layer.Epi.HasValue && layer.Mdp.HasValue && layer.AdjustablePremiumRatePct is >0 && loading>0)
      layer.Epi=decimal.Round(layer.Mdp.Value/layer.AdjustablePremiumRatePct.Value/loading*100m,4,MidpointRounding.AwayFromZero);
    else if(!layer.AdjustablePremiumRatePct.HasValue && layer.Mdp.HasValue && layer.Epi is >0 && loading>0)
      layer.AdjustablePremiumRatePct=decimal.Round(layer.Mdp.Value/layer.Epi.Value/loading*100m,8,MidpointRounding.AwayFromZero);
   }
   if (string.IsNullOrWhiteSpace(layer.Loading) && layer.Epi is >0 && layer.AdjustablePremiumRatePct is >0 && layer.Mdp is >=0)
   {
    try { var percent=decimal.Round(layer.Mdp.Value/layer.Epi.Value/layer.AdjustablePremiumRatePct.Value*10000m,8,MidpointRounding.AwayFromZero); layer.Loading=percent.ToString("0.########",CultureInfo.InvariantCulture)+"/100"; }
    catch (OverflowException) { /* Leave extreme ratios unset; never invent or overwrite loading. */ }
   }
   if(layer.Mdp is >=0 and <=99999999999999m && layer.NumberOfInstallments is >0 and <=120 && layer.Installments is not null && layer.Installments.Count==layer.NumberOfInstallments && layer.Installments.All(row=>row is not null && row.SettlementDate is null))
   {
    var amounts=XolCalculations.InstallmentAmounts(layer.Mdp.Value,layer.NumberOfInstallments,Math.Clamp(currencyDecimalPlaces,0,4));
    layer.Installments=layer.Installments.Select(row=>row.Amount.HasValue || row.Sequence<1 || row.Sequence>amounts.Length?row:row with{Amount=amounts[row.Sequence-1]}).ToList();
   }

  }
  catch (OverflowException) { throw new ArgumentException("Layer amounts exceed supported financial storage."); }
 }
 private static bool TryLoading(string? raw,out decimal factor)
 {
  factor=0;var text=(raw??"").Trim();var parts=text.Split('/');
  bool Number(string value,out decimal result)=>decimal.TryParse(value.Trim(),NumberStyles.AllowDecimalPoint,CultureInfo.InvariantCulture,out result)&&result>=0;
  if(parts.Length==2 && Number(parts[0],out var numerator)&&Number(parts[1],out var denominator)&&denominator>0){factor=numerator/denominator;return true;}
  if(text.EndsWith('%')&&Number(text[..^1],out var percent)){factor=percent/100m;return true;}
  if(Number(text,out var number)&&number<=1){factor=number;return true;}
  return false;
 }

}
