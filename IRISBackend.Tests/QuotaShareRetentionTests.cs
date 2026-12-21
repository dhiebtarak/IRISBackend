using IRISBackend.DTOs;
using IRISBackend.Services;
using Xunit;
namespace IRISBackend.Tests;
public sealed class QuotaShareRetentionTests
{
 [Theory][InlineData(80,20)][InlineData(0,100)][InlineData(100,0)][InlineData(33.33333333,66.66666667)]
 public void RetentionIsComplementOfCession(decimal cession,decimal retention)
 {var r=new PropContractRequest{Kind="QuotaShare",Capacity=50000000,CessionPct=cession,RetentionPct=1};Assert.Equal(retention,ProportionalCalculations.QuotaShareRetention(r));Assert.Equal(ProportionalCalculations.Round(50000000*retention/100,3),ProportionalCalculations.Summary(r,3).RetentionAmount);}
}
public sealed partial class OutgoingRemittanceIntegrationTests
{
 [Fact]public async Task QuotaShareRetentionPreviewSaveAndReopenUseDerivedValue()
 {var api=Prop();var r=await PropRequest();r.CessionPct=80;r.RetentionPct=null;var preview=await api.Preview(r,default);Assert.True(preview.Succeeded,preview.Error?.Message);Assert.Equal(1000000m,preview.Value!.RetentionAmount);r.SaveDraft=false;r.RetentionPct=99;var saved=await api.Save(null,r,default);Assert.True(saved.Succeeded,saved.Error?.Message);var reopened=await api.Get(saved.Value!.ContractId,default);Assert.Equal(20m,reopened.Value!.Details.RetentionPct);Assert.Equal(80m,reopened.Value.Details.CessionPct);Assert.Equal(1000000m,reopened.Value.Financials.RetentionAmount);var bad=await PropRequest();bad.CessionPct=101;Assert.Equal(400,(await api.Save(null,bad,default)).StatusCode);}
}
