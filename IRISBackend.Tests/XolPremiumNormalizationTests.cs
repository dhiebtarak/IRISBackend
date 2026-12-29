using IRISBackend.DTOs;
using IRISBackend.Services;
using Xunit;
namespace IRISBackend.Tests;
public sealed class XolPremiumNormalizationTests
{
 [Fact]public void AnyThreePremiumInputsCalculateTheFourth()
 {
  var mdp=new XolLayerRequest{Epi=2000000m,AdjustablePremiumRatePct=6m,Loading="80/100"};XolLayerNormalizer.Normalize(mdp);Assert.Equal(96000m,mdp.Mdp);
  var epi=new XolLayerRequest{Mdp=96000m,AdjustablePremiumRatePct=6m,Loading="80%"};XolLayerNormalizer.Normalize(epi);Assert.Equal(2000000m,epi.Epi);
  var rate=new XolLayerRequest{Mdp=96000m,Epi=2000000m,Loading="0.8"};XolLayerNormalizer.Normalize(rate);Assert.Equal(6m,rate.AdjustablePremiumRatePct);
  var loading=new XolLayerRequest{Mdp=96000m,Epi=2000000m,AdjustablePremiumRatePct=6m};XolLayerNormalizer.Normalize(loading);Assert.Equal("80/100",loading.Loading);
 }
 [Fact]public void AmbiguousZeroInputsAndHistoricalManualLoadingAreNotOverwritten()
 {
  var ambiguous=new XolLayerRequest{Mdp=0,AdjustablePremiumRatePct=0,Loading="80/100"};XolLayerNormalizer.Normalize(ambiguous);Assert.Null(ambiguous.Epi);
  var zero=new XolLayerRequest{Epi=2000000,AdjustablePremiumRatePct=0,Loading="80/100"};XolLayerNormalizer.Normalize(zero);Assert.Equal(0m,zero.Mdp);
  var historical=new XolLayerRequest{Epi=2000000,AdjustablePremiumRatePct=6,Mdp=96000,Loading="as agreed"};XolLayerNormalizer.Normalize(historical);Assert.Equal("as agreed",historical.Loading);Assert.Equal(96000m,historical.Mdp);
 }
}
