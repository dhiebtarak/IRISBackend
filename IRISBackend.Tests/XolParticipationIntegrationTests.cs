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
 [Fact]public async Task XolReadyAllowsMissingSignedShareAndOwnerCanSetParticipationUntilBinding()
 {
  var service=Xol();var input=await XolRequest();input.SignedSharePct=null;
  var created=await service.SaveAsync(null,input,default);Assert.True(created.Succeeded,created.Error?.Message);var c=created.Value!;
  var ready=await service.ReadyAsync(c.ContractId,c.Details.Version,default);Assert.True(ready.Succeeded,ready.Error?.Message);Assert.Equal("ReadyForPlacement",ready.Value!.Status);Assert.True(ready.Value.CanEditParticipation);Assert.False(ready.Value.CanManagePlacement);Assert.Null(ready.Value.Layers[0].DueToUsMdp);
  var version=ready.Value.Details.Version;
  Assert.Equal(403,(await Xol("Back Officer").UpdateParticipationAsync(c.ContractId,new(version,3,2),default)).StatusCode);
  Assert.Equal(403,(await Xol("Front Officer","finance-user").UpdateParticipationAsync(c.ContractId,new(version,3,2),default)).StatusCode);
  var participation=await service.UpdateParticipationAsync(c.ContractId,new(version,3,2),default);Assert.True(participation.Succeeded,participation.Error?.Message);Assert.True(participation.Value!.CanManagePlacement);Assert.Equal(1920m,participation.Value.Layers[0].DueToUsMdp);
  Assert.Equal(409,(await service.UpdateParticipationAsync(c.ContractId,new(version,3,2),default)).StatusCode);
  var user=new XolUser("Front Officer","back-user");var accessor=new RequestAccessor{HttpContext=new DefaultHttpContext{User=new ClaimsPrincipal(new ClaimsIdentity([new System.Security.Claims.Claim(ClaimTypes.NameIdentifier,"back-user")],"test"))}};
  var placement=new ContractPlacementService(new ContractPlacementRepository(_db),new ContractReadService(new ContractRepository(_db,NullLogger<ContractRepository>.Instance),user,accessor),user,accessor,_db);
  Assert.True((await placement.AddPanelAsync(c.ContractId,new ContractPanelRequestDto{IdCounterparty=_panels[0].IdCounterparty,WrittenSharePct=2,SignedSharePct=1,BrokeragePct=10})).Succeeded);
  var current=(await service.GetAsync(c.ContractId,default)).Value!;
  Assert.Equal(400,(await service.UpdateParticipationAsync(c.ContractId,new(current.Details.Version,3,.5m),default)).StatusCode);
  _db.ChangeTracker.Clear();current=(await service.GetAsync(c.ContractId,default)).Value!;Assert.Equal(2m,current.Details.SignedSharePct);
  var edited=await service.UpdateParticipationAsync(c.ContractId,new(current.Details.Version,4,3),default);Assert.True(edited.Succeeded,edited.Error?.Message);
  var panel=await _db.ContractPanels.SingleAsync(p=>p.IdContract==c.ContractId);Assert.Equal(960m,panel.GrossPremium);
  Assert.True((await placement.ConfirmPanelAsync(c.ContractId,panel.IdPanel)).Succeeded);Assert.True((await placement.StartBindingAsync(c.ContractId)).Succeeded);
  current=(await service.GetAsync(c.ContractId,default)).Value!;Assert.False(current.CanEditParticipation);
  Assert.Equal(409,(await service.UpdateParticipationAsync(c.ContractId,new(current.Details.Version,4,3),default)).StatusCode);
 }
}
