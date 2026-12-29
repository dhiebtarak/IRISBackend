using System.Security.Claims;
using IRISBackend.Models;
using IRISBackend.Services;
using Microsoft.AspNetCore.Http;
using Microsoft.EntityFrameworkCore;
using Xunit;
namespace IRISBackend.Tests;
public sealed partial class OutgoingRemittanceIntegrationTests
{
 private XolInstallmentFollowupService Followup(string position="Back Officer")=>new(_db,new XolUser(position,"back-user"),new RequestAccessor{HttpContext=new DefaultHttpContext{User=new ClaimsPrincipal(new ClaimsIdentity([new System.Security.Claims.Claim(ClaimTypes.NameIdentifier,"back-user")],"test"))}});
 [Fact]
 public async Task XolFollowupRemindersRespectCurrentLayerRecipientsIntervalAndPayment()
 {
  var employee=new AspNetRole{Id="xol-employee",Name=IdentityRoles.Employee,NormalizedName="EMPLOYEE"};_db.AspNetRoles.Add(employee);
  var back=await _db.AspNetUsers.FindAsync("back-user");back!.Roles.Add(employee);
  var locked=new AspNetUser{Id="xol-locked",UserName="locked",Position="Back Officer",Department="Reassurance",FullName="Locked",LockoutEnabled=true,LockoutEnd=DateTimeOffset.MaxValue,Roles=[employee]};
  var configured=new AspNetUser{Id="xol-configured",UserName="configured",Position="Back Officer",Department="Reassurance",FullName="No back-office module",Roles=[employee],AspNetUserClaims=[new(){ClaimType=ModuleAccessCatalog.ConfigurationClaimType,ClaimValue="true"}]};_db.AspNetUsers.AddRange(locked,configured);await _db.SaveChangesAsync();
  var input=await XolRequest();input.Layers[0].Installments=[new(1,DateOnly.FromDateTime(DateTime.UtcNow.AddDays(-29)),32000,null)];input.Layers.Add(new(){Cover=100,Retention=10,NumberOfInstallments=1,Installments=[new(1,DateOnly.FromDateTime(DateTime.UtcNow.AddDays(-1)),50,null)]});
  var c=(await Xol().SaveAsync(null,input,default)).Value!;var entity=await _db.Contracts.FindAsync(c.ContractId);entity!.Status="Bound";await _db.SaveChangesAsync();
  var service=Followup();Assert.Equal(403,(await Followup("Front Officer").ListAsync(null,null,null,1,25,default)).StatusCode);
  var listed=await service.ListAsync(c.Umr,"Overdue",null,1,25,default);Assert.True(listed.Succeeded,listed.Error?.Message);var row=Assert.Single(listed.Value!.Items);Assert.Equal(29,row.OverdueDays);Assert.Equal(32000m,row.Amount);Assert.Null(row.LastReminderAt);
  Assert.Empty((await service.ListAsync(c.Umr,"Pending",null,1,25,default)).Value!.Items);
  Assert.True((await service.SendDueAsync(DateTime.UtcNow,default)).Succeeded);Assert.Empty(await _db.Notifications.Where(n=>n.NotificationType=="XolInstallmentReminder").ToListAsync());
  var sent=await service.SendAsync(row.Id,15,default);Assert.True(sent.Succeeded,sent.Error?.Message);var note=Assert.Single(await _db.Notifications.Where(n=>n.NotificationType=="XolInstallmentReminder").ToListAsync());Assert.Equal("back-user",note.RecipientUserId);Assert.Contains("contracts/xol/",note.TargetRoute);
  Assert.Equal(409,(await service.SendAsync(row.Id,15,default)).StatusCode);
  var now=DateTime.UtcNow;Assert.Equal(0,(await service.SendDueAsync(now.AddDays(14),default)).Value);Assert.Equal(1,(await service.SendDueAsync(now.AddDays(46),default)).Value);Assert.Equal(0,(await service.SendDueAsync(now.AddDays(46),default)).Value);
  Assert.Equal(2,await _db.Notifications.CountAsync(n=>n.NotificationType=="XolInstallmentReminder"));
  var installment=await _db.Set<XolInstallment>().FindAsync(row.Id);installment!.SettlementDate=DateOnly.FromDateTime(now);await _db.SaveChangesAsync();
  Assert.Empty((await service.ListAsync(c.Umr,null,null,1,25,default)).Value!.Items);Assert.Equal(404,(await service.SendAsync(row.Id,15,default)).StatusCode);Assert.Equal(0,(await service.SendDueAsync(now.AddDays(90),default)).Value);
  var advanced=await Xol().ActivateLayerAsync(c.ContractId,c.Layers[1].Id,c.Details.Version,default);Assert.True(advanced.Succeeded);Assert.Equal(2,Assert.Single((await service.ListAsync(c.Umr,null,null,1,25,default)).Value!.Items).Layer);
 }
 [Fact]
 public async Task XolReminderDeploymentUpgradesAndRepeatsWithoutFinancialChanges()
 {
  var c=await Xol().SaveAsync(null,await XolRequest(),default);Assert.True(c.Succeeded);
  var before=await _db.Set<XolInstallment>().Select(i=>new{i.Id,i.Amount,i.SettlementDate}).ToListAsync();
  await _db.Database.ExecuteSqlRawAsync("DROP INDEX IX_XOL_INSTALLMENT_REMINDERS ON dbo.XOL_INSTALLMENT; ALTER TABLE dbo.XOL_INSTALLMENT DROP CONSTRAINT CK_XOL_REMINDER_INTERVAL; DECLARE @df sysname=(SELECT dc.name FROM sys.default_constraints dc JOIN sys.columns col ON col.default_object_id=dc.object_id WHERE dc.parent_object_id=OBJECT_ID('dbo.XOL_INSTALLMENT') AND col.name='ReminderIntervalDays'); IF @df IS NOT NULL EXEC('ALTER TABLE dbo.XOL_INSTALLMENT DROP CONSTRAINT '+@df); ALTER TABLE dbo.XOL_INSTALLMENT DROP COLUMN LastReminderAt,ReminderIntervalDays;");
  var sql=await File.ReadAllTextAsync(XolSqlFile("20261222_xol_installment_reminders.sql"));await _db.Database.ExecuteSqlRawAsync(sql);await _db.Database.ExecuteSqlRawAsync(sql);_db.ChangeTracker.Clear();
  await _db.Database.ExecuteSqlRawAsync(await File.ReadAllTextAsync(XolSqlFile("20261222_xol_operations_readiness.sql")));
  Assert.Equal(before,await _db.Set<XolInstallment>().Select(i=>new{i.Id,i.Amount,i.SettlementDate}).ToListAsync());Assert.All(await _db.Set<XolInstallment>().ToListAsync(),i=>{Assert.Null(i.LastReminderAt);Assert.Equal(15,i.ReminderIntervalDays);});
 }
}
