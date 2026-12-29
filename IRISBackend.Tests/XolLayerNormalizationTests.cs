using IRISBackend.DTOs;
using IRISBackend.Services;
using Xunit;
namespace IRISBackend.Tests;
public sealed class XolLayerNormalizationTests
{
 [Theory][InlineData(null,1000000,5000000)][InlineData(4000000,null,5000000)][InlineData(4000000,1000000,null)]
 public void AnyTwoLayerAmountsDeriveTheThird(int? cover,int? retention,int? capacity)
 {var r=new XolLayerRequest{Cover=cover,Retention=retention,Capacity=capacity,Epi=2000000,Mdp=96000,AdjustablePremiumRatePct=6};XolLayerNormalizer.Normalize(r);Assert.Equal(4000000m,r.Cover);Assert.Equal(1000000m,r.Retention);Assert.Equal(5000000m,r.Capacity);Assert.Equal("80/100",r.Loading);}
 [Fact]public void ManualLoadingIsPreservedAndDerivedCapacityStaysAuthoritative()
 {var r=new XolLayerRequest{Cover=10,Retention=2,Capacity=12,Loading="75/100",Epi=100,Mdp=5,AdjustablePremiumRatePct=10};XolLayerNormalizer.Normalize(r);Assert.Equal("75/100",r.Loading);r.Capacity=11;XolLayerNormalizer.Normalize(r);Assert.Equal(12m,r.Capacity);}
}
public sealed partial class OutgoingRemittanceIntegrationTests
{
 [Fact]public async Task XolDerivesLayerAmountsAndLoadingBeforeSaveAndReopensThem()
 {var request=await XolRequest();var layer=request.Layers[0];layer.Cover=null;layer.Retention=1000000;layer.Capacity=5000000;layer.Epi=2000000;layer.Mdp=96000;layer.AdjustablePremiumRatePct=6;layer.Loading=null;var saved=await Xol().SaveAsync(null,request,default);Assert.True(saved.Succeeded,saved.Error?.Message);var reopened=await Xol().GetAsync(saved.Value!.ContractId,default);var actual=reopened.Value!.Layers[0];Assert.Equal(4000000m,actual.Details.Cover);Assert.Equal(5000000m,actual.Capacity);Assert.Equal("80/100",actual.Details.Loading);}
}
