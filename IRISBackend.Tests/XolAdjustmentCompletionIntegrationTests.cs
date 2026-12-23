using IRISBackend.DTOs;
using IRISBackend.Models;
using Microsoft.EntityFrameworkCore;
using Xunit;
namespace IRISBackend.Tests;
public sealed partial class OutgoingRemittanceIntegrationTests
{
 [Fact]public async Task XolAdjustmentCompletesOnlyMissingBoundLayerTermsAndKeepsHistorySnapshot()
 {
  var service=Xol();var input=await XolRequest();input.Layers[0].Epi=null;input.Layers[0].Mdp=null;input.Layers[0].AdjustablePremiumRatePct=null;
  var created=await service.SaveAsync(null,input,default);Assert.True(created.Succeeded,created.Error?.Message);var c=created.Value!;
  var entity=await _db.Contracts.FindAsync(c.ContractId);entity!.Status="Bound";await _db.SaveChangesAsync();
  var applied=await Xol("Back Officer","finance-user").ApplyAdjustmentAsync(c.ContractId,c.Layers[0].Id,new(c.Details.Version,2150000m,2000000m,5.26m,96000m),default);
  Assert.True(applied.Succeeded,applied.Error?.Message);var layer=applied.Value!.Layers[0];Assert.Equal(2000000m,layer.Details.Epi);Assert.Equal(96000m,layer.Details.Mdp);Assert.Equal(5.26m,layer.Details.AdjustablePremiumRatePct);Assert.True(layer.Version>c.Layers[0].Version);
  Assert.Equal(17090m,Assert.Single(layer.Adjustments!).AdditionalPremium);Assert.Equal(1920m,entity.GrossPremium);
  var invalid=await service.ApplyAdjustmentAsync(c.ContractId,layer.Id,new(applied.Value.Details.Version,2150000m,3000000m),default);Assert.Equal(400,invalid.StatusCode);
  _db.ChangeTracker.Clear();var reopened=(await service.GetAsync(c.ContractId,default)).Value!;Assert.Equal(2000000m,reopened.Layers[0].Details.Epi);Assert.Single(reopened.Layers[0].Adjustments!);
 }
 [Fact]public async Task XolAdjustmentCannotFillMissingMdpAfterInvoicing()
 {
  var service=Xol();var input=await XolRequest();input.Layers[0].Mdp=null;input.Layers[0].Epi=null;input.Layers[0].AdjustablePremiumRatePct=null;
  var c=(await service.SaveAsync(null,input,default)).Value!;var entity=await _db.Contracts.FindAsync(c.ContractId);entity!.Status="Bound";
  _db.Invoices.Add(new Invoice{IdContract=c.ContractId,IdCurrency=_receipt.IdCurrency,InvoiceNumber="XOL-GUARD-001",InvoiceType="CEDENT_PREMIUM_INVOICE",GrossPremium=100,NetPremium=100,InvoiceDate=new(2026,12,22),CreatedBy="back-user",IdUser="back-user",Status="Issued"});await _db.SaveChangesAsync();
  var result=await service.ApplyAdjustmentAsync(c.ContractId,c.Layers[0].Id,new(c.Details.Version,2150000m,2000000m,5.26m,96000m),default);Assert.Equal(409,result.StatusCode);
  _db.ChangeTracker.Clear();Assert.Null((await service.GetAsync(c.ContractId,default)).Value!.Layers[0].Details.Mdp);Assert.Empty(await _db.Set<XolLayerAdjustment>().Where(row=>row.LayerId==c.Layers[0].Id).ToListAsync());
 }
 [Fact]public async Task XolAdjustmentRejectsCompletedTermsThatWouldOverflowStoredRol()
 {
  var service=Xol();var input=await XolRequest();input.Layers[0].Cover=.0001m;input.Layers[0].Epi=null;input.Layers[0].AdjustablePremiumRatePct=100m;
  var created=await service.SaveAsync(null,input,default);Assert.True(created.Succeeded,created.Error?.Message);var c=created.Value!;
  var entity=await _db.Contracts.FindAsync(c.ContractId);entity!.Status="Bound";await _db.SaveChangesAsync();
  var result=await service.ApplyAdjustmentAsync(c.ContractId,c.Layers[0].Id,new(c.Details.Version,1m,1000000000000m),default);Assert.Equal(400,result.StatusCode);Assert.Contains("ROL",result.Error!.Message);
  _db.ChangeTracker.Clear();Assert.Null((await service.GetAsync(c.ContractId,default)).Value!.Layers[0].Details.Epi);Assert.Empty(await _db.Set<XolLayerAdjustment>().Where(row=>row.LayerId==c.Layers[0].Id).ToListAsync());
 }

}
