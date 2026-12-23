using System.Security.Claims;
using IRISBackend.DTOs;
using IRISBackend.Models;
using IRISBackend.Repositories;
using IRISBackend.Services;
using Microsoft.AspNetCore.Http;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;
namespace IRISBackend.Tests;
public sealed partial class OutgoingRemittanceIntegrationTests
{
 [Fact]public async Task XolPanelAmountsUseFullTreatyReinsurerSignedShareWithoutApplyingContractShareTwice()
 {
  var input=await XolRequest();input.SignedSharePct=15;input.WrittenSharePct=20;input.Layers[0].Mdp=50000;input.Layers[0].CashLoss=100000;input.Layers.Add(new(){Cover=3000000,Retention=0,Mdp=2480});
  var service=Xol();var created=await service.SaveAsync(null,input,default);Assert.True(created.Succeeded,created.Error?.Message);var c=created.Value!;Assert.True((await service.ReadyAsync(c.ContractId,c.Details.Version,default)).Succeeded);
  var user=new XolUser("Front Officer","back-user");var accessor=new RequestAccessor{HttpContext=new DefaultHttpContext{User=new ClaimsPrincipal(new ClaimsIdentity([new System.Security.Claims.Claim(ClaimTypes.NameIdentifier,"back-user")],"test"))}};
  var placement=new ContractPlacementService(new ContractPlacementRepository(_db),new ContractReadService(new ContractRepository(_db,NullLogger<ContractRepository>.Instance),user,accessor),user,accessor,_db);
  var added=await placement.AddPanelAsync(c.ContractId,new ContractPanelRequestDto{IdCounterparty=_panels[0].IdCounterparty,WrittenSharePct=20,SignedSharePct=10,BrokeragePct=2.5m});Assert.True(added.Succeeded,added.Error?.Message);
  var view=(await service.GetAsync(c.ContractId,default)).Value!;var panel=Assert.Single(view.Panels);Assert.Equal(c.Umr,view.Umr);Assert.Equal(input.InceptionDate,view.Details.InceptionDate);
  Assert.Equal(5000m,panel.Layers![0].Mdp);Assert.Equal(125m,panel.Layers[0].BrokerageAmount);Assert.Equal(4875m,panel.Layers[0].NetPremium);Assert.Equal(10000m,panel.Layers[0].CashLoss);
  Assert.Equal(248m,panel.Layers[1].Mdp);Assert.Equal(6.2m,panel.Layers[1].BrokerageAmount);Assert.Equal(241.8m,panel.Layers[1].NetPremium);
  var entity=await _db.ContractPanels.SingleAsync(p=>p.IdContract==c.ContractId);entity.SignedSharePct=null;await _db.SaveChangesAsync();
  panel=Assert.Single((await service.GetAsync(c.ContractId,default)).Value!.Panels);Assert.All(panel.Layers!,row=>{Assert.Null(row.Mdp);Assert.Null(row.NetPremium);Assert.Null(row.Capacity);});
 }
}
