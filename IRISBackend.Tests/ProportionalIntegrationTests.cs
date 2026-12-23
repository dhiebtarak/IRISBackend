using AutoMapper;using IRISBackend.DTOs;using IRISBackend.Models;using IRISBackend.Repositories;using IRISBackend.Services;using IRISBackend.Validators;using Microsoft.AspNetCore.Http;using Microsoft.EntityFrameworkCore;using Microsoft.Extensions.Logging.Abstractions;using System.Security.Claims;using Xunit;
namespace IRISBackend.Tests;
public sealed partial class OutgoingRemittanceIntegrationTests
{
 private ProportionalContractService Prop(string position="Front Officer",string user="back-user")
 {
  var repository=new ContractRepository(_db,NullLogger<ContractRepository>.Instance);var map=new MapperConfiguration(c=>{c.AddProfile<IRISBackend.Mappings.XolMappingProfile>();c.AddProfile<IRISBackend.Mappings.ProportionalMappingProfile>();},NullLoggerFactory.Instance).CreateMapper();
  return new(new(_db),repository,new ReferenceDataRepository(_db),new CoverageSelectionService(new CoverageRepository(_db)),new ContractUmrGenerator(repository),new XolUser(position,user),new RequestAccessor{HttpContext=new DefaultHttpContext{User=new ClaimsPrincipal(new ClaimsIdentity([new System.Security.Claims.Claim(ClaimTypes.NameIdentifier,user)],"test"))}},new PropContractRequestValidator(),map,new(),new(new(),new(),new(),new()),new(),new(),new());
 }
 private async Task<PropContractRequest> PropRequest(string kind="QuotaShare")
 {var x=await XolRequest();return new(){Kind=kind,SaveDraft=false,Name="Proportional fixture",CounterpartyId=x.CounterpartyId,CurrencyId=x.CurrencyId,InceptionDate=x.InceptionDate,ExpiryDate=x.ExpiryDate,CoverageSelection=x.CoverageSelection,Capacity=5000000,RetentionPct=25,CessionPct=75,CedentRetention=500000,MaximumCession=null,NumberOfSurplusLines=9,Epi=2000000,StartingCommissionPct=30,WrittenSharePct=25,SignedSharePct=20};}
 [Theory][InlineData("QuotaShare")][InlineData("Surplus")]
 public async Task ProportionalCreatesAndReopensBothTypesWithSharedReferences(string kind)
 {var service=Prop();var r=await PropRequest(kind);var created=await service.Save(null,r,default);Assert.True(created.Succeeded,created.Error?.Message+string.Join(";",created.Error?.Errors??[]));Assert.Equal("Draft",created.Value!.Status);Assert.Equal(5000000m,created.Value.Financials.Capacity);Assert.Equal(kind,created.Value.Details.Kind);Assert.Equal(1350000m,created.Value.Financials.NetPremium);var loaded=await service.Get(created.Value.ContractId,default);Assert.True(loaded.Succeeded);Assert.Equal(created.Value.Umr,loaded.Value!.Umr);Assert.Equal(1,loaded.Value.Details.Version);var stale=await service.Save(created.Value.ContractId,r,default);Assert.Equal(409,stale.StatusCode);Assert.Equal(403,(await Prop("Front Officer","finance-user").Get(created.Value.ContractId,default)).StatusCode);Assert.True((await Prop("Back Officer","finance-user").Get(created.Value.ContractId,default)).Succeeded);Assert.Equal(403,(await Prop("Back Officer").Save(null,r,default)).StatusCode);}
 [Fact]public async Task ProportionalSurplusPersistsCalculatedMaximumCessionInsteadOfClientAmount()
 {
  var service=Prop();var request=await PropRequest("Surplus");request.CoInsurancePct=50;
  var result=await service.Save(null,request,default);Assert.True(result.Succeeded,result.Error?.Message);
  Assert.Equal(4500000m,result.Value!.Details.MaximumCession);
  _db.ChangeTracker.Clear();var contract=await _db.Contracts.Include(c=>c.ContractTreatyProp).ThenInclude(t=>t.ContractTreatyPropSurplu).SingleAsync(c=>c.IdContract==result.Value.ContractId);
  Assert.Equal(4500000m,contract.ContractTreatyProp.ContractTreatyPropSurplu.MaxCessionAmount);Assert.Equal(5000000m,contract.ContractTreatyProp.Capacity);
 }
 [Fact]public async Task ProportionalIncompleteDraftHasNoUmrAndInvalidTypeIsRejected(){var s=Prop();var draft=await s.Save(null,new(),default);Assert.True(draft.Succeeded,draft.Error?.Message);Assert.Null(draft.Value!.Umr);var fac=await _db.Contracts.FindAsync(_invoice.IdContract);fac!.IsCurrent=true;await _db.SaveChangesAsync();Assert.Equal(409,(await s.Get(_invoice.IdContract,default)).StatusCode);Assert.Equal(400,(await s.Save(null,new(){Kind="XOL"},default)).StatusCode);}

 [Fact] public async Task ProportionalStatementPersistsOverrideAndLinkedPartialReserveRelease()
 {
  var fo=Prop();var created=await fo.Save(null,await PropRequest(),default);Assert.True(created.Succeeded,created.Error?.Message);var id=created.Value!.ContractId;
  var configured=await fo.SaveFrequency(id,new(){Version=created.Value.Details.Version,Frequency="Quarterly",StatementDelay=1,SettlementDelay=2},default);Assert.True(configured.Succeeded,configured.Error?.Message);
  var r=await fo.SaveReserves(id,new(){Version=configured.Value!.Details.Version,Reserves=[new(){Kind="Premium",RatePct=10,InterestPct=5,TaxPct=10},new(){Kind="Claim",RatePct=0}]},default);Assert.True(r.Succeeded,r.Error?.Message);
  var bo=Prop("Back Officer");var first=r.Value!.Statements.First();var input=new PropStatementRequest{Version=r.Value.Details.Version,SaveDraft=true,ReceivingDate=first.PeriodEnd.AddDays(2),ReserveEventDate=first.PeriodEnd,Entries=new(){["Premium"]=1000,["Commission"]=50},ManualOverrides=["Commission"]};
  var draft=await bo.SaveStatement(id,first.Id,input,default);Assert.True(draft.Succeeded,draft.Error?.Message);Assert.Equal(850,draft.Value!.Statements[0].Balance);Assert.Null(draft.Value.Statements[0].ReceivingDate);Assert.Contains("Commission",draft.Value.Statements[0].Input!.ManualOverrides);
  input.Version=draft.Value.Details.Version;input.SaveDraft=false;var submitted=await bo.SaveStatement(id,first.Id,input,default);Assert.True(submitted.Succeeded,submitted.Error?.Message);Assert.Equal(170,submitted.Value!.Statements[0].ShareAmount);
  var retention=await _db.Set<PropRetainedReserve>().SingleAsync(x=>x.StatementId==first.Id);Assert.Equal(100,retention.OriginalAmount);
  var second=submitted.Value.Statements[1];var next=new PropStatementRequest{Version=submitted.Value.Details.Version,SaveDraft=false,ReceivingDate=second.PeriodEnd,ReserveEventDate=second.PeriodEnd,Entries=new(){["Premium"]=0,["PremiumReserveReleased"]=40,["InterestOnReserve"]=3,["Tax"]=1},ManualOverrides=["PremiumReserveReleased","InterestOnReserve","Tax"]};
  var released=await bo.SaveStatement(id,second.Id,next,default);Assert.True(released.Succeeded,released.Error?.Message);Assert.Equal(40,retention.ReleasedAmount);var release=await _db.Set<PropReserveRelease>().SingleAsync(x=>x.StatementId==second.Id);Assert.Equal(retention.Id,release.RetentionId);Assert.Equal(3,release.InterestAmount);Assert.Equal("ManuallyOverridden",release.ValueSource);
  _db.ChangeTracker.Clear();var reopened=await bo.Get(id,default);Assert.True(reopened.Succeeded);Assert.Equal(3,reopened.Value!.Statements[1].Calculation!.Entries["InterestOnReserve"]);
  Assert.Equal(403,(await fo.SaveStatement(id,second.Id,next,default)).StatusCode);
 }
 [Fact] public async Task ProportionalRejectsCrossContractStatementAndOverRelease()
 {
  var fo=Prop();var a=await fo.Save(null,await PropRequest(),default);var b=await fo.Save(null,await PropRequest("Surplus"),default);
  var configured=await fo.SaveFrequency(a.Value!.ContractId,new(){Version=a.Value.Details.Version},default);Assert.True(configured.Succeeded,configured.Error?.Message);
  var bo=Prop("Back Officer");Assert.Equal(404,(await bo.CalculateStatement(b.Value!.ContractId,configured.Value!.Statements[0].Id,new(),default)).StatusCode);
  var s=configured.Value.Statements[0];var input=new PropStatementRequest{Version=configured.Value.Details.Version,SaveDraft=false,ReceivingDate=s.PeriodEnd,Entries=new(){["Premium"]=100,["PremiumReserveReleased"]=1},ManualOverrides=["PremiumReserveReleased"]};
  var result=await bo.SaveStatement(a.Value.ContractId,s.Id,input,default);Assert.Equal(400,result.StatusCode);_db.ChangeTracker.Clear();var reopened=await bo.Get(a.Value.ContractId,default);Assert.Equal("NotReceived",reopened.Value!.Statements[0].Status);Assert.Empty(await _db.Set<PropReserveRelease>().ToListAsync());
 }

 [Fact] public async Task ProportionalClosingDraftsAreScopedConfirmedAndRequireValidation()
 {
  var fo=Prop();var c=await fo.Save(null,await PropRequest(),default);var id=c.Value!.ContractId;var configured=await fo.SaveFrequency(id,new(){Version=c.Value.Details.Version},default);var contract=await _db.Contracts.FindAsync(id);contract!.Status="Bound";
  foreach(var source in _panels)_db.ContractPanels.Add(new(){IdContract=id,IdCounterparty=source.IdCounterparty,Role="Reinsurer",Status="Confirmed",WrittenSharePct=10,SignedSharePct=10,BrokeragePct=4.5m,OtherDeductions=100});
  _db.ContractPanels.Add(new(){IdContract=id,IdCounterparty=_panels[0].IdCounterparty,Role="Reinsurer",Status="Draft",WrittenSharePct=1,SignedSharePct=1});await _db.SaveChangesAsync();_db.ChangeTracker.Clear();
  var bo=Prop("Back Officer");var first=configured.Value!.Statements.First();var submitted=await bo.SaveStatement(id,first.Id,new(){Version=configured.Value.Details.Version,SaveDraft=false,ReceivingDate=first.PeriodEnd,Entries=new(){["Premium"]=1000}},default);Assert.True(submitted.Succeeded,submitted.Error?.Message);
  var closing=await bo.RecordClosing(id,first.Id,new(){Version=submitted.Value!.Details.Version,IssueDate=first.PeriodEnd},default);Assert.True(closing.Succeeded,closing.Error?.Message);Assert.Equal($"PROP-{id}-S{first.Number}",closing.Value!.Statements.First().PremiumReference);var rows=closing.Value!.Statements.First().Closings;Assert.Equal(2,rows.Count);Assert.Equal(140,rows.Sum(x=>x.PremiumSignedLine));Assert.Equal(133.7m,rows.Sum(x=>x.NetPayable));Assert.All(rows,x=>Assert.Equal(4.5m,x.BrokeragePct));Assert.All(rows,x=>Assert.Equal(10,x.OtherDeductions));
  Assert.Equal(409,(await Service(_db).ConfirmRemittanceAsync(rows[0].Id,default)).StatusCode);
  var validated=await bo.ValidateClosing(id,first.Id,rows[0].Id,new(){Version=closing.Value.Details.Version},default);Assert.True(validated.Succeeded,validated.Error?.Message);Assert.True(validated.Value!.Statements.First().Closings.Single(x=>x.Id==rows[0].Id).Validated);Assert.False(validated.Value.Statements.First().Closings.Single(x=>x.Id==rows[1].Id).Validated);
  var line=await _db.RemittanceRefs.FindAsync(rows[0].Id);Assert.Null(line!.ClosingIssuedDate);
  Assert.Equal(409,(await Service(_db).ConfirmRemittancesForDisbursementAsync(new(){RemittanceIds=[rows[1].Id]},default)).StatusCode);
  var pdf=await Service(_db).GetRemittanceClosingPdfAsync(rows[0].Id,default);Assert.True(pdf.Succeeded,pdf.Error?.Message);Assert.True(pdf.Value!.Content.Length>100);
  var grouped=await Service(_db).CreateOutgoingClosingAsync(new(){RemittanceIds=[rows[0].Id]},default);Assert.True(grouped.Succeeded,grouped.Error?.Message);

  Assert.Equal(403,(await fo.FollowUps(null,null,1,default)).StatusCode);Assert.Single((await bo.FollowUps("Proportional fixture","Closed",1,default)).Value!);
 }
 [Fact] public async Task ProportionalReminderRepeatsAfterIntervalWithoutDuplicates()
 {
  var fo=Prop();var c=await fo.Save(null,await PropRequest(),default);var configured=await fo.SaveFrequency(c.Value!.ContractId,new(){Version=c.Value.Details.Version},default);var first=configured.Value!.Statements[0];var bo=Prop("Back Officer");var submitted=await bo.SaveStatement(c.Value.ContractId,first.Id,new(){Version=configured.Value.Details.Version,SaveDraft=false,ReceivingDate=first.PeriodEnd,Entries=new(){["Premium"]=100}},default);Assert.True(submitted.Succeeded,submitted.Error?.Message);
  var now=DateTime.UtcNow;await ProportionalClosingReminderService.Dispatch(_db,now,default);Assert.Empty(await _db.Notifications.Where(n=>n.NotificationType=="ProportionalClosingReminder").ToListAsync());
  var reminder=await bo.Reminder(c.Value.ContractId,first.Id,new(){Version=submitted.Value!.Details.Version},default);Assert.True(reminder.Succeeded,reminder.Error?.Message);var count=await _db.Notifications.CountAsync(n=>n.NotificationType=="ProportionalClosingReminder");Assert.True(count>0);
  await ProportionalClosingReminderService.Dispatch(_db,now.AddDays(16),default);Assert.Equal(count*2,await _db.Notifications.CountAsync(n=>n.NotificationType=="ProportionalClosingReminder"));await ProportionalClosingReminderService.Dispatch(_db,now.AddDays(16),default);Assert.Equal(count*2,await _db.Notifications.CountAsync(n=>n.NotificationType=="ProportionalClosingReminder"));
 }

 [Theory][InlineData("QuotaShare")][InlineData("Surplus")]
 public async Task ProportionalUsesExistingPlacementWorkflowThroughBinding(string kind)
 {
  var fo=Prop();var created=await fo.Save(null,await PropRequest(kind),default);var id=created.Value!.ContractId;var ready=await fo.Ready(id,new(){Version=created.Value.Details.Version},default);Assert.True(ready.Succeeded,ready.Error?.Message);
  var access=new RequestAccessor{HttpContext=new DefaultHttpContext{User=new ClaimsPrincipal(new ClaimsIdentity([new System.Security.Claims.Claim(ClaimTypes.NameIdentifier,"back-user")],"test"))}};var user=new XolUser("Front Officer","back-user");var read=new ContractReadService(new ContractRepository(_db,NullLogger<ContractRepository>.Instance),user,access);var panels=new ContractPlacementService(new ContractPlacementRepository(_db),read,user,access,_db,new());
  var added=await panels.AddPanelAsync(id,new(){IdCounterparty=_panels[0].IdCounterparty,WrittenSharePct=20,SignedSharePct=20,PremiumReference="REINSURER-REF",BrokeragePct=2.5m,Status="Draft"},default);Assert.True(added.Succeeded,added.Error?.Message+string.Join(";",added.Error?.Errors??[]));
  var panel=await _db.ContractPanels.SingleAsync(p=>p.IdContract==id);Assert.Equal(2000000,panel.GrossPremium);Assert.Equal(1350000,panel.NetPremium);Assert.Equal(2.5m,panel.BrokeragePct);
  var confirmed=await panels.ConfirmPanelAsync(id,panel.IdPanel,default);Assert.True(confirmed.Succeeded,confirmed.Error?.Message);
  var bound=await panels.StartBindingAsync(id,default);Assert.True(bound.Succeeded,bound.Error?.Message);var reopened=await Prop("Back Officer").Get(id,default);Assert.True(reopened.Succeeded);Assert.Equal("Bound",reopened.Value!.Status);Assert.Equal("Confirmed",reopened.Value.Panels.Single().Status);
  Assert.True(await _db.Notifications.AnyAsync(n=>n.EntityId==id&&n.NotificationType=="ProportionalContractBound"));
 }

 [Fact]public async Task ProportionalRejectsAnUnrepresentable100PercentConversion()
 {var r=await PropRequest();r.SignedSharePct=0.00000001m;var fo=Prop();var c=await fo.Save(null,r,default);var configured=await fo.SaveFrequency(c.Value!.ContractId,new(){Version=c.Value.Details.Version},default);var first=configured.Value!.Statements[0];var rejected=await Prop("Back Officer").SaveStatement(c.Value.ContractId,first.Id,new(){Version=configured.Value.Details.Version,SaveDraft=false,IsAt100Percent=false,ReceivingDate=first.PeriodEnd,Entries=new(){["Premium"]=10000000000}},default);Assert.Equal(400,rejected.StatusCode);Assert.Contains("storage",rejected.Error!.Message);_db.ChangeTracker.Clear();Assert.Equal("NotReceived",(await fo.Get(c.Value.ContractId,default)).Value!.Statements[0].Status);}

 [Fact]public async Task ProportionalNotificationsResolveTheContractRatherThanStatementId()
 {var fo=Prop();var created=await fo.Save(null,await PropRequest(),default);var configured=await fo.SaveFrequency(created.Value!.ContractId,new(){Version=created.Value.Details.Version},default);var statement=configured.Value!.Statements[0];_db.Notifications.Add(new(){RecipientUserId="back-user",RecipientRole="Back Officer",NotificationType="ProportionalClosingReminder",EntityType="PROP_STATEMENT",EntityId=statement.Id,Title="Reminder",Message="Test",CreatedAt=DateTime.UtcNow});await _db.SaveChangesAsync();var result=await Service(_db).GetNotificationsAsync(false,default);Assert.True(result.Succeeded,result.Error?.Message);var notification=Assert.Single(result.Value!,n=>n.EntityType=="PROP_STATEMENT");Assert.Equal(created.Value.ContractId,notification.ContractId);Assert.Equal(statement.Id,notification.EntityId);Assert.Equal($"/workspace/reassurance/back-officer/contracts/proportional/{created.Value.ContractId}",notification.TargetRoute);}
 [Fact]public async Task InvoiceNotificationsResolveTheirRelatedContract()
 {_db.Notifications.Add(new(){RecipientUserId="back-user",RecipientRole="Back Officer",NotificationType="INVOICE",EntityType="INVOICE",EntityId=_invoice.IdInvoice,Title="Invoice",Message="Test",CreatedAt=DateTime.UtcNow});await _db.SaveChangesAsync();var result=await Service(_db).GetNotificationsAsync(false,default);var notification=Assert.Single(result.Value!,n=>n.EntityType=="INVOICE");Assert.Equal(_invoice.IdContract,notification.ContractId);Assert.Equal(_invoice.IdInvoice,notification.InvoiceId);Assert.Contains($"contracts/{_invoice.IdContract}/overview?invoiceId={_invoice.IdInvoice}",notification.TargetRoute);}

 [Fact]public async Task ProportionalManualCessionAndShareEntryFlagsSurviveReopening()
 {
  var fo=Prop();var request=await PropRequest("Surplus");request.MaximumCession=7000000;request.NumberOfSurplusLines=null;
  var created=await fo.Save(null,request,default);Assert.True(created.Succeeded,created.Error?.Message);Assert.Equal(7000000m,created.Value!.Details.MaximumCession);Assert.Equal(7500000m,created.Value.Financials.Capacity);
  var configured=await fo.SaveFrequency(created.Value.ContractId,new(){Version=created.Value.Details.Version},default);Assert.True(configured.Succeeded,configured.Error?.Message);
  var bo=Prop("Back Officer");var id=created.Value.ContractId;var statement=configured.Value!.Statements[0];
  var input=new PropStatementRequest{Version=configured.Value.Details.Version,ApplyShareToEntries=true,Entries=new(){["Premium"]=10000},SaveDraft=true};
  var saved=await bo.SaveStatement(id,statement.Id,input,default);Assert.True(saved.Succeeded,saved.Error?.Message);
  _db.ChangeTracker.Clear();var reopened=await bo.Get(id,default);var draft=reopened.Value!.Statements[0];Assert.Equal(2000m,draft.Input!.Entries["Premium"]);Assert.True(draft.Input.EntriesAreAtShare);Assert.Equal(draft.Balance,draft.ShareAmount);
  draft.Input.Version=reopened.Value.Details.Version;var again=await bo.SaveStatement(id,statement.Id,draft.Input,default);Assert.True(again.Succeeded,again.Error?.Message);Assert.Equal(2000m,again.Value!.Statements[0].Input!.Entries["Premium"]);
  var preview=await fo.PreviewPanel(id,new(){SignedSharePct=10,WrittenSharePct=15,BrokeragePct=5},default);Assert.True(preview.Succeeded);Assert.Equal(200000m,preview.Value!.Epi);Assert.Equal(750000m,preview.Value.Financials.Capacity);
 }

 [Theory][InlineData("Retention")][InlineData("Cession")][InlineData("Lines")]
 public async Task ProportionalSurplusPersistsAllThreeInputPairs(string missing)
 {
  var service=Prop();var request=await PropRequest("Surplus");request.CedentRetention=missing=="Retention"?null:500000;request.MaximumCession=missing=="Cession"?null:4500000;request.NumberOfSurplusLines=missing=="Lines"?null:9;
  var result=await service.Save(null,request,default);Assert.True(result.Succeeded,result.Error?.Message+string.Join(";",result.Error?.Errors??[]));
  _db.ChangeTracker.Clear();var loaded=await service.Get(result.Value!.ContractId,default);Assert.Equal(500000m,loaded.Value!.Details.CedentRetention);Assert.Equal(4500000m,loaded.Value.Details.MaximumCession);Assert.Equal(9,loaded.Value.Details.NumberOfSurplusLines);
  var preview=await service.PreviewPanel(result.Value.ContractId,new(){SignedSharePct=5,WrittenSharePct=10,BrokeragePct=5,OtherDeductionsPercentage=2},default);Assert.True(preview.Succeeded);Assert.Equal(100000m,preview.Value!.Epi);Assert.Equal(250000m,preview.Value.Financials.Capacity);Assert.Equal(25000m,preview.Value.CedentRetention);Assert.Equal(225000m,preview.Value.MaximumCession);Assert.Equal(63000m,preview.Value.Financials.NetPremium);
  Assert.Empty(await _db.ContractPanels.Where(x=>x.IdContract==result.Value.ContractId).ToListAsync());Assert.Equal(403,(await Prop("Front Officer","finance-user").PreviewPanel(result.Value.ContractId,new(){SignedSharePct=5},default)).StatusCode);
 }

 [Fact]public async Task ProportionalSubmittedEditsReplaceReserveEffectsAndPreserveRevisionHistory()
 {
  var fo=Prop();var created=await fo.Save(null,await PropRequest(),default);var id=created.Value!.ContractId;
  var configured=await fo.SaveFrequency(id,new(){Version=created.Value.Details.Version},default);
  var reserves=await fo.SaveReserves(id,new(){Version=configured.Value!.Details.Version,Reserves=[new(){Kind="Premium",RatePct=10,InterestPct=5,TaxPct=20},new(){Kind="Claim",RatePct=0}]},default);
  var bo=Prop("Back Officer");var statement=reserves.Value!.Statements[0];
  var submitted=await bo.SaveStatement(id,statement.Id,new(){Version=reserves.Value.Details.Version,SaveDraft=false,ApplyShareToEntries=false,ReceivingDate=statement.PeriodEnd,UnderwritingYear=2025,StatementYear=2026,Entries=new(){["Premium"]=1000}},default);Assert.True(submitted.Succeeded,submitted.Error?.Message);Assert.True(submitted.Value!.Statements[0].CanEdit);
  var preview=await bo.CalculateStatement(id,statement.Id,new(){ApplyShareToEntries=false,Entries=new(){["Premium"]=1500}},default);Assert.True(preview.Succeeded,preview.Error?.Message);Assert.Equal(100m,(await _db.Set<PropRetainedReserve>().AsNoTracking().SingleAsync(x=>x.StatementId==statement.Id)).OriginalAmount);
  var edited=await bo.SaveStatement(id,statement.Id,new(){Version=submitted.Value.Details.Version,SaveDraft=false,ApplyShareToEntries=false,ReceivingDate=statement.PeriodEnd,StatementYear=2027,Entries=new(){["Premium"]=2000}},default);Assert.True(edited.Succeeded,edited.Error?.Message+string.Join(";",edited.Error?.Errors??[]));
  _db.ChangeTracker.Clear();var loaded=await bo.Get(id,default);var row=loaded.Value!.Statements[0];Assert.Equal(200m,(await _db.Set<PropRetainedReserve>().SingleAsync(x=>x.StatementId==row.Id)).OriginalAmount);Assert.Single(row.Input!.Revisions);Assert.Equal(2025,row.UnderwritingYear);Assert.Equal(2027,row.StatementYear);Assert.Equal("Submitted",row.Status);
  var added=await bo.AddStatement(id,row.Id,new(){Version=loaded.Value.Details.Version,StatementYear=2028},default);Assert.True(added.Succeeded,added.Error?.Message);var extra=added.Value!.Statements.Single(x=>x.Number==5);Assert.Equal(row.PeriodStart,extra.PeriodStart);Assert.Equal(row.PeriodEnd,extra.PeriodEnd);Assert.Equal(2028,extra.StatementYear);Assert.Equal(2025,extra.UnderwritingYear);Assert.Equal(409,(await bo.AddStatement(id,row.Id,new(){Version=loaded.Value.Details.Version},default)).StatusCode);
 }
 [Fact]public async Task ProportionalEditedReleasesAreReversedBeforeBeingReapplied()
 {
  var fo=Prop();var created=await fo.Save(null,await PropRequest(),default);var id=created.Value!.ContractId;var frequency=await fo.SaveFrequency(id,new(){Version=created.Value.Details.Version},default);var configured=await fo.SaveReserves(id,new(){Version=frequency.Value!.Details.Version,Reserves=[new(){Kind="Premium",RatePct=10,InterestPct=5,TaxPct=20},new(){Kind="Claim",RatePct=0}]},default);
  var bo=Prop("Back Officer");var first=configured.Value!.Statements[0];var second=configured.Value.Statements[1];
  var original=await bo.SaveStatement(id,first.Id,new(){Version=configured.Value.Details.Version,SaveDraft=false,ApplyShareToEntries=false,ReceivingDate=first.PeriodEnd,Entries=new(){["Premium"]=1000}},default);Assert.True(original.Succeeded,original.Error?.Message);
  var released=await bo.SaveStatement(id,second.Id,new(){Version=original.Value!.Details.Version,SaveDraft=false,ApplyShareToEntries=false,ReceivingDate=second.PeriodEnd,Entries=new(){["Premium"]=0}},default);Assert.True(released.Succeeded,released.Error?.Message);
  Assert.Equal(5m,released.Value!.Statements[1].Calculation!.Entries["InterestOnReserve"]);Assert.Equal(1m,released.Value.Statements[1].Calculation!.Entries["Tax"]);Assert.False(released.Value.Statements[0].CanEdit);
  var edited=await bo.SaveStatement(id,second.Id,new(){Version=released.Value.Details.Version,SaveDraft=false,ApplyShareToEntries=false,ReceivingDate=second.PeriodEnd,Entries=new(){["Premium"]=0,["PremiumReserveReleased"]=40},ManualOverrides=["PremiumReserveReleased"]},default);Assert.True(edited.Succeeded,edited.Error?.Message);
  _db.ChangeTracker.Clear();Assert.Equal(40m,(await _db.Set<PropRetainedReserve>().SingleAsync(x=>x.StatementId==first.Id)).ReleasedAmount);var release=await _db.Set<PropReserveRelease>().SingleAsync(x=>x.StatementId==second.Id);Assert.Equal(2m,release.InterestAmount);Assert.Equal(.4m,release.TaxAmount);
 }
 [Fact]public async Task ProportionalClosedStatementsUseSeparateCorrections()
 {
  var fo=Prop();var created=await fo.Save(null,await PropRequest(),default);var id=created.Value!.ContractId;var configured=await fo.SaveFrequency(id,new(){Version=created.Value.Details.Version},default);var statement=configured.Value!.Statements[0];var stored=await _db.Set<PropStatement>().SingleAsync(x=>x.Id==statement.Id);stored.Status="Closed";stored.Balance=100;await _db.SaveChangesAsync();var bo=Prop("Back Officer");var loaded=await bo.Get(id,default);Assert.False(loaded.Value!.Statements[0].CanEdit);
  var blocked=await bo.SaveStatement(id,statement.Id,new(){Version=loaded.Value.Details.Version,SaveDraft=false,ReceivingDate=statement.PeriodEnd,Entries=new(){["Premium"]=200}},default);Assert.Equal(409,blocked.StatusCode);
  var added=await bo.AddStatement(id,statement.Id,new(){Version=loaded.Value.Details.Version},default);Assert.True(added.Succeeded,added.Error?.Message);var correction=added.Value!.Statements.Single(x=>x.Number==5);Assert.Equal(statement.Id,correction.CorrectionOfStatementId);Assert.Equal(100m,added.Value.Statements.Single(x=>x.Id==statement.Id).Balance);
 }

 [Fact]public async Task ProportionalEditingKeepsHistoricalDeficitRecords()
 {
  var fo=Prop();var created=await fo.Save(null,await PropRequest(),default);var id=created.Value!.ContractId;var configured=await fo.SaveFrequency(id,new(){Version=created.Value.Details.Version},default);var row=configured.Value!.Statements[0];var bo=Prop("Back Officer");
  var saved=await bo.SaveStatement(id,row.Id,new(){Version=configured.Value.Details.Version,SaveDraft=false,ApplyShareToEntries=false,ReceivingDate=row.PeriodEnd,Entries=new(){["Premium"]=100}},default);Assert.True(saved.Succeeded,saved.Error?.Message);
  var statement=await _db.Set<PropStatement>().SingleAsync(x=>x.Id==row.Id);var historical=new PropDeficit{PropId=statement.PropId,OriginStatementId=row.Id,OriginPeriodStart=row.PeriodStart,OriginPeriodEnd=row.PeriodEnd,OriginalAmount=50,RemainingAmount=50,Status="Available",CreatedAt=DateTime.UtcNow,CreatedBy="back-user",IsAt100Percent=true};_db.Add(historical);await _db.SaveChangesAsync();var historicalId=historical.Id;
  var edited=await bo.SaveStatement(id,row.Id,new(){Version=saved.Value!.Details.Version,SaveDraft=false,ApplyShareToEntries=false,ReceivingDate=row.PeriodEnd,Entries=new(){["Premium"]=200}},default);Assert.True(edited.Succeeded,edited.Error?.Message);
  _db.ChangeTracker.Clear();var kept=await _db.Set<PropDeficit>().SingleAsync(x=>x.Id==historicalId);Assert.Equal(50m,kept.OriginalAmount);Assert.Equal(0m,kept.RemainingAmount);Assert.Equal("Revised",kept.Status);Assert.Contains("Deficits",edited.Value!.Statements[0].Input!.Revisions.Single().Ledger);
 }
}
