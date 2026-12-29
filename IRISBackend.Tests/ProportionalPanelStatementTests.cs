using IRISBackend.DTOs;
using IRISBackend.Models;
using IRISBackend.Services;
using Microsoft.EntityFrameworkCore;
using Xunit;
namespace IRISBackend.Tests;
public sealed partial class OutgoingRemittanceIntegrationTests
{
 [Theory][InlineData("QuotaShare",true)][InlineData("Surplus",true)][InlineData("QuotaShare",false)][InlineData("Surplus",false)]
 public async Task ReinsurerStatementBrokerageIsScopedReadOnlyAndMatchesClosing(string kind,bool at100)
 {
  var c=await ContractForUnsavedAdditional(kind);var first=c.Statements[0];
  var panel=new ContractPanel{IdContract=c.ContractId,IdCounterparty=_panels[0].IdCounterparty,Role="Reinsurer",Status="Confirmed",WrittenSharePct=15,SignedSharePct=10,BrokeragePct=5};
  _db.ContractPanels.Add(panel);await _db.SaveChangesAsync();
  var bo=Prop("Back Officer");
  var saved=await bo.SaveStatement(c.ContractId,first.Id,new(){Version=c.Details.Version,SaveDraft=false,IsAt100Percent=at100,ReceivingDate=first.PeriodEnd,Entries=new(){["Premium"]=at100?1000:200}},default);
  Assert.True(saved.Succeeded,saved.Error?.Message);
  var stored=await _db.Set<PropStatement>().FindAsync(first.Id);var originalJson=stored!.CalculationInputs;
  var view=await bo.PanelStatement(c.ContractId,panel.IdPanel,first.Id,default);
  Assert.True(view.Succeeded,view.Error?.Message);var dto=view.Value!.Statement;
  Assert.False(dto.CanEdit);Assert.False(dto.CanDelete);Assert.False(dto.IsAt100Percent);
  Assert.Equal(100m,dto.Input!.Entries["Premium"]);Assert.Equal(30m,dto.Input.Entries["Commission"]);
  Assert.Equal(3.5m,dto.Input.Entries["Brokerage"]);Assert.Equal(66.5m,dto.Balance);
  Assert.Equal(dto.Calculation!.TotalCredit-dto.Calculation.TotalDebit,dto.Calculation.Balance);
  Assert.Equal(originalJson,stored.CalculationInputs);
  Assert.Equal(saved.Value!.Details.Version,(await bo.Get(c.ContractId,default)).Value!.Details.Version);
  Assert.DoesNotContain("Brokerage",(await bo.Get(c.ContractId,default)).Value!.Statements.Single(s=>s.Id==first.Id).Input!.Entries.Keys);
  var export=await bo.ExportPanelStatement(c.ContractId,panel.IdPanel,first.Id,default);
  Assert.True(export.Succeeded,export.Error?.Message);var xml=StatementExcelExportTests.ReadSheet(export.Value!).ToString();Assert.Contains("Brokerage",xml);Assert.Contains("3.5",xml);Assert.Contains("Reinsurer",xml);
  var closed=await bo.RecordClosing(c.ContractId,first.Id,new(){Version=saved.Value.Details.Version,IssueDate=first.PeriodEnd},default);
  Assert.True(closed.Succeeded,closed.Error?.Message);
  var line=closed.Value!.Statements.Single(s=>s.Id==first.Id).Closings.Single();Assert.Equal(dto.Balance,line.NetPayable);
  panel.BrokeragePct=99;panel.SignedSharePct=20;await _db.SaveChangesAsync();
  var snapshot=await bo.PanelStatement(c.ContractId,panel.IdPanel,first.Id,default);Assert.True(snapshot.Succeeded,snapshot.Error?.Message);
  Assert.Equal(5m,snapshot.Value!.BrokeragePct);Assert.Equal(10m,snapshot.Value.SharePct);Assert.Equal(66.5m,snapshot.Value.Statement.Balance);
  var other=await Prop().Save(null,await PropRequest(kind),default);
  Assert.Equal(404,(await bo.PanelStatement(other.Value!.ContractId,panel.IdPanel,first.Id,default)).StatusCode);
  Assert.Equal(404,(await bo.PanelStatement(c.ContractId,panel.IdPanel,int.MaxValue,default)).StatusCode);
  Assert.Equal(403,(await Prop("Front Officer","finance-user").PanelStatement(c.ContractId,panel.IdPanel,first.Id,default)).StatusCode);
 }
 [Fact]public async Task ReinsurerStatementRequiresSavedValuesAndConfiguredRates()
 {
  var c=await ContractForUnsavedAdditional();var source=c.Statements[0];
  var panel=new ContractPanel{IdContract=c.ContractId,IdCounterparty=_panels[0].IdCounterparty,Role="Reinsurer",Status="Draft",SignedSharePct=10};
  _db.ContractPanels.Add(panel);await _db.SaveChangesAsync();var bo=Prop("Back Officer");
  Assert.Equal(409,(await bo.PanelStatement(c.ContractId,panel.IdPanel,source.Id,default)).StatusCode);
  var saved=await bo.SaveStatement(c.ContractId,source.Id,new(){Version=c.Details.Version,SaveDraft=true,Entries=new(){["Premium"]=100}},default);Assert.True(saved.Succeeded,saved.Error?.Message);
  Assert.Equal(409,(await bo.PanelStatement(c.ContractId,panel.IdPanel,source.Id,default)).StatusCode);
 }
}
