using IRISBackend.Models;
using IRISBackend.Services;
using Microsoft.EntityFrameworkCore;
using Xunit;
namespace IRISBackend.Tests;
public sealed partial class OutgoingRemittanceIntegrationTests
{
 private static string XolSqlFile(string name,[System.Runtime.CompilerServices.CallerFilePath]string source="")=>Path.GetFullPath(Path.Combine(Path.GetDirectoryName(source)!,"..","docs",name));
 [Fact]
 public async Task XolSequentialActivationAllowsUnpaidInstallmentsAndAuditsActor()
 {
  var service=Xol();var input=await XolRequest();input.Layers.Add(new(){Cover=1000,Retention=100,NumberOfInstallments=1,Installments=[new(1,new DateOnly(2026,1,1),500,null)]});input.Layers.Add(new(){Cover=1000,Retention=100});
  var created=await service.SaveAsync(null,input,default);Assert.True(created.Succeeded,created.Error?.Message);var c=created.Value!;
  Assert.Equal(409,(await service.ActivateLayerAsync(c.ContractId,c.Layers[1].Id,c.Details.Version,default)).StatusCode);
  var entity=await _db.Contracts.FindAsync(c.ContractId);entity!.Status="Bound";await _db.SaveChangesAsync();
  Assert.Equal(409,(await service.ActivateLayerAsync(c.ContractId,c.Layers[2].Id,c.Details.Version,default)).StatusCode);
  Assert.Equal(403,(await Xol("Front Officer","finance-user").ActivateLayerAsync(c.ContractId,c.Layers[1].Id,c.Details.Version,default)).StatusCode);
  var advanced=await Xol("Back Officer","finance-user").ActivateLayerAsync(c.ContractId,c.Layers[1].Id,c.Details.Version,default);Assert.True(advanced.Succeeded,advanced.Error?.Message);
  Assert.Equal("Previously active",advanced.Value!.Layers[0].Status);Assert.Equal("In progress",advanced.Value.Layers[1].Status);Assert.True(advanced.Value.Layers[2].CanActivate);
  Assert.All(advanced.Value.Layers[0].Installments,i=>Assert.Null(i.Details.SettlementDate));
  Assert.Equal(409,(await service.ActivateLayerAsync(c.ContractId,c.Layers[2].Id,c.Details.Version,default)).StatusCode);
  var next=await service.ActivateLayerAsync(c.ContractId,c.Layers[2].Id,advanced.Value.Details.Version,default);Assert.True(next.Succeeded,next.Error?.Message);
  var history=await _db.Set<XolLayerActivation>().Where(a=>a.IdContract==c.ContractId).OrderBy(a=>a.Id).ToListAsync();Assert.Equal(2,history.Count);Assert.Equal("finance-user",history[0].ActivatedBy);Assert.Equal("back-user",history[1].ActivatedBy);
  Assert.Equal("In progress",(await service.GetAsync(c.ContractId,default)).Value!.Layers[2].Status);
 }
 [Fact]
 public async Task XolActivationDeploymentIsRepeatableAndPreservesUnpaidData()
 {
  var created=await Xol().SaveAsync(null,await XolRequest(),default);Assert.True(created.Succeeded);
  var before=await _db.Set<XolInstallment>().Select(i=>new{i.Id,i.Amount,i.SettlementDate}).ToListAsync();
  var sql=await File.ReadAllTextAsync(XolSqlFile("20261222_xol_layer_activation.sql"));
  // Emulate upgrading the old schema, only inside this disposable test database.
  await _db.Database.ExecuteSqlRawAsync("DROP TABLE dbo.XOL_LAYER_ACTIVATION; ALTER TABLE dbo.CONTRACT_XOL_TERMS DROP CONSTRAINT FK_CONTRACT_XOL_TERMS_CONTRACT_TREATY_NONPROP_ActiveLayerId; DROP INDEX IX_CONTRACT_XOL_TERMS_ActiveLayerId ON dbo.CONTRACT_XOL_TERMS; ALTER TABLE dbo.CONTRACT_XOL_TERMS DROP COLUMN ActiveLayerId;");
  await _db.Database.ExecuteSqlRawAsync(sql);await _db.Database.ExecuteSqlRawAsync(sql);
  Assert.Equal(before,await _db.Set<XolInstallment>().Select(i=>new{i.Id,i.Amount,i.SettlementDate}).ToListAsync());
  Assert.NotNull((await Xol().GetAsync(created.Value!.ContractId,default)).Value);
 }
}

