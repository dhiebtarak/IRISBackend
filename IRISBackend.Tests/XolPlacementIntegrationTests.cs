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
 [Fact]
 public async Task XolPlacementMovesThroughGuardedStatusesAndPersistsPanelShares()
 {
  var xol=Xol();var created=await xol.SaveAsync(null,await XolRequest(),default);Assert.True(created.Succeeded,created.Error?.Message);
  var c=created.Value!;
  Assert.Equal(403,(await Xol("Back Officer").ReadyAsync(c.ContractId,c.Details.Version,default)).StatusCode);
  Assert.Equal(403,(await Xol("Front Officer","finance-user").ReadyAsync(c.ContractId,c.Details.Version,default)).StatusCode);
  Assert.Equal(409,(await xol.ReadyAsync(c.ContractId,c.Details.Version-1,default)).StatusCode);
  var ready=await xol.ReadyAsync(c.ContractId,c.Details.Version,default);Assert.True(ready.Succeeded,ready.Error?.Message);Assert.Equal("ReadyForPlacement",ready.Value!.Status);Assert.True(ready.Value.CanManagePlacement);Assert.False(ready.Value.CanEdit);
  var user=new XolUser("Front Officer","back-user");var accessor=new RequestAccessor{HttpContext=new DefaultHttpContext{User=new ClaimsPrincipal(new ClaimsIdentity([new System.Security.Claims.Claim(ClaimTypes.NameIdentifier,"back-user")],"test"))}};
  var read=new ContractReadService(new ContractRepository(_db,NullLogger<ContractRepository>.Instance),user,accessor);
  var placement=new ContractPlacementService(new ContractPlacementRepository(_db),read,user,accessor,_db);
  var missingBrokerage=await placement.AddPanelAsync(c.ContractId,new ContractPanelRequestDto{IdCounterparty=_panels[0].IdCounterparty,WrittenSharePct=2,SignedSharePct=1});Assert.Equal(400,missingBrokerage.StatusCode);
  var added=await placement.AddPanelAsync(c.ContractId,new ContractPanelRequestDto{IdCounterparty=_panels[0].IdCounterparty,WrittenSharePct=2,SignedSharePct=1,BrokeragePct=10});Assert.True(added.Succeeded,added.Error?.Message+string.Join(";",added.Error?.Errors??[]));
  var panel=await _db.ContractPanels.SingleAsync(p=>p.IdContract==c.ContractId);Assert.Equal(960m,panel.GrossPremium);Assert.Equal(864m,panel.NetPremium);
  var placed=await xol.GetAsync(c.ContractId,default);Assert.Equal("PlacementInProgress",placed.Value!.Status);Assert.False(placed.Value.CanBind);Assert.Equal(10m,Assert.Single(placed.Value.Panels).BrokeragePct);
  var amounts=Assert.Single(Assert.Single(placed.Value.Panels).Layers!);Assert.Equal(960m,amounts.Mdp);Assert.Equal(96m,amounts.BrokerageAmount);Assert.Equal(864m,amounts.NetPremium);Assert.Equal(40000m,amounts.Cover);Assert.Equal(10000m,amounts.Retention);Assert.Equal(50000m,amounts.Capacity);Assert.Equal("In progress",amounts.Status);
  Assert.True((await placement.ConfirmPanelAsync(c.ContractId,panel.IdPanel)).Succeeded);
  Assert.True((await xol.GetAsync(c.ContractId,default)).Value!.CanBind);
  var bound=await placement.StartBindingAsync(c.ContractId);Assert.True(bound.Succeeded,bound.Error?.Message);
  Assert.True(await _db.Notifications.AnyAsync(n => n.EntityId == c.ContractId && n.NotificationType == "XolContractBound" && n.TargetRoute == $"/workspace/reassurance/back-officer/contracts/xol/{c.ContractId}"));
  Assert.False(await _db.Notifications.AnyAsync(n => n.EntityId == c.ContractId && n.NotificationType == "ContractReadyForDebitNote"));
  var reopened=(await xol.GetAsync(c.ContractId,default)).Value!;Assert.Equal("Bound",reopened.Status);Assert.False(reopened.CanManagePlacement);Assert.True(reopened.CanManageDocuments);
  Assert.False((await Xol("Back Officer").GetAsync(c.ContractId,default)).Value!.CanManagePlacement);
  Assert.Equal(409,(await xol.ReadyAsync(c.ContractId,reopened.Details.Version,default)).StatusCode);
 }
}
