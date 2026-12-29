using IRISBackend.DTOs;
using IRISBackend.Services;
using Xunit;
namespace IRISBackend.Tests;
public sealed class XolInstallmentCalculationTests
{
 [Fact]public void CurrencyRoundedSplitsPreserveTotalsAndDifferByAtMostOneMinorUnit()
 {
  Assert.Equal(new[]{33.33m,33.33m,33.34m},XolCalculations.InstallmentAmounts(100,3,2));
  var small=XolCalculations.InstallmentAmounts(.6m,100,2);Assert.Equal(.6m,small.Sum());Assert.All(small,x=>Assert.InRange(x,0m,.01m));
  Assert.Equal(new[]{33m,33m,34m},XolCalculations.InstallmentAmounts(100,3,0));
  Assert.Equal(100.005m,XolCalculations.InstallmentAmounts(100.005m,3,3).Sum());
 }
 [Fact]public void MissingAmountsAreFilledButExplicitAndSettledAmountsArePreserved()
 {
  var layer=new XolLayerRequest{Mdp=100,NumberOfInstallments=3,Installments=[new(1,null,null,null),new(2,null,5m,null),new(3,null,null,null)]};
  XolLayerNormalizer.Normalize(layer,2);Assert.Equal(new decimal?[]{33.33m,5m,33.34m},layer.Installments.Select(x=>x.Amount));
  layer.Installments=[new(1,null,10m,new DateOnly(2026,1,1)),new(2,null,null,null),new(3,null,null,null)];
  XolLayerNormalizer.Normalize(layer,2);Assert.Equal(10m,layer.Installments[0].Amount);Assert.Null(layer.Installments[1].Amount);
 }
}
