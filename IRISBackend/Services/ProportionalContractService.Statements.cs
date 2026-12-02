using IRISBackend.DTOs;using IRISBackend.Models;using System.Text.Json;
namespace IRISBackend.Services;
public sealed partial class ProportionalContractService
{
 private static PropStatement Statement(Contract c,int id)=>c.ContractTreatyProp.Statements.SingleOrDefault(s=>s.Id==id)??throw new PropRuleException("Statement not found on this contract.",404);
 private static void ValidateStatement(PropStatementRequest r)
 {
  Require(r.Entries is not null&&r.ManualOverrides is not null,"Statement entries and overrides are required.");var codes=StatementCalculationService.Items.Select(i=>i.Code).ToHashSet();Require(r.Entries.Keys.All(codes.Contains)&&r.ManualOverrides.All(codes.Contains),"Unknown statement entry code.");
  foreach(var amount in r.Entries.Values.Concat(new[]{r.EarnedPremium,r.IncurredLosses,r.OutstandingClaims,r.OtherConfirmedExpenses}))Require(!amount.HasValue||Math.Abs(amount.Value)<=99999999999999m&&decimal.Round(amount.Value,4)==amount,"Statement money amounts support at most four decimal places.");
  Require(!r.ActualLossRatioPct.HasValue||Math.Abs(r.ActualLossRatioPct.Value)<=99999999999m&&decimal.Round(r.ActualLossRatioPct.Value,8)==r.ActualLossRatioPct,"Invalid reported loss ratio.");
 }
 public Task<ServiceResult<StatementCalculationResult>> CalculateStatement(int id,int statementId,PropStatementRequest r,CancellationToken ct)=>Run(id,false,false,null,(c,u)=>{
  Require(FrontOfficerAccessRules.IsBackOfficer(u),"Only Back Officers can calculate a statement.",403);ValidateStatement(r);var s=Statement(c,statementId);return Task.FromResult(calculations.Calculate(c,s,r));},ct:ct);
 public Task<ServiceResult<PropContractResponse>> SaveStatement(int id,int statementId,PropStatementRequest r,CancellationToken ct)=>Update(id,true,r.Version,(c,u)=>{
  ValidateStatement(r);var s=Statement(c,statementId);Require(s.Status is "NotReceived" or "Draft","Submitted statements are immutable; a correction workflow must be agreed before changing them.",409);
  if(!r.SaveDraft){Require(r.ReceivingDate.HasValue,"Receiving date is required.");Require(r.Entries.TryGetValue("Premium",out var premium)&&premium.HasValue,"Premium is required.");Require(c.IdCurrency.HasValue&&!string.IsNullOrWhiteSpace(c.Umr),"Create the treaty before submitting a statement.");}
  var result=calculations.Calculate(c,s,r);Require(new[]{result.TotalCredit,result.TotalDebit,result.Balance,result.ShareAmount??0}.All(x=>Math.Abs(x)<=99999999999999m),"Statement totals exceed supported financial storage.");Require(result.Profit is null||result.Profit.NewDeficit<=99999999999999m,"Calculated deficit exceeds supported financial storage.");if(!r.SaveDraft&&r.IsAt100Percent)Require(result.AppliedSharePct.HasValue,"Enter the configured contract share before submitting a 100% statement.");
  if(!r.SaveDraft&&c.ContractTreatyProp.PcApplicable&&result.PendingRules.Any(x=>x.StartsWith("Profit commission")))throw new PropRuleException("Complete the profit commission calculation bases before submission.");
  var now=DateTime.UtcNow;
  foreach(var item in StatementCalculationService.Items)
  {var entry=s.Entries.SingleOrDefault(e=>e.Code==item.Code);if(entry is null){entry=new(){Code=item.Code,CreatedAt=now,CreatedBy=u.Id};s.Entries.Add(entry);}entry.Amount=result.Entries[item.Code];entry.IsManualOverride=r.ManualOverrides.Contains(item.Code);entry.ValueSource=entry.IsManualOverride?"ManuallyOverridden":item.Code is "Commission" or "PremiumReserveRetained" or "LossReserveRetained" or "PremiumReserveReleased" or "LossReserveReleased" or "InterestOnReserve" or "Tax" or "ProfitCommission"?"Calculated":"Manual";entry.UpdatedAt=now;entry.UpdatedBy=u.Id;}
  r.Entries=result.Entries.ToDictionary(x=>x.Key,x=>(decimal?)x.Value);s.CalculationInputs=JsonSerializer.Serialize(r);s.CalculationBreakdown=JsonSerializer.Serialize(result);s.IsAt100Percent=r.IsAt100Percent;s.AppliedShareBasis=result.AppliedShareBasis;s.AppliedSharePct=result.AppliedSharePct;s.TotalCredit=result.TotalCredit;s.TotalDebit=result.TotalDebit;s.Balance=result.Balance;s.ShareAmount=result.ShareAmount;s.DraftReceivingDate=r.ReceivingDate;
  if(r.SaveDraft)s.Status="Draft";
  else
  {
   s.ReceivingDate=r.ReceivingDate;s.Status="Submitted";var f=c.ContractTreatyProp.Frequency!;s.ExpectedSettlementDate=frequency.AddDelay(r.ReceivingDate!.Value,f.SettlementDelayUnit,f.SettlementDelay);
   s.AmountAt100Percent=r.IsAt100Percent?result.Balance:result.AppliedSharePct is >0?ProportionalCalculations.Round(result.Balance*100m/result.AppliedSharePct.Value,Precision(c)):null;
   Require(!s.AmountAt100Percent.HasValue||Math.Abs(s.AmountAt100Percent.Value)<=99999999999999m,"Converted 100% statement amount exceeds supported financial storage.");
   var source=c.ContractTreatyProp.Statements.SelectMany(x=>x.Retentions).ToArray();
   foreach(var kind in new[]{"Premium","Claim"})
   {
    var retainCode=kind=="Premium"?"PremiumReserveRetained":"LossReserveRetained";var releaseCode=kind=="Premium"?"PremiumReserveReleased":"LossReserveReleased";
    var retained=Math.Max(0,result.Entries[retainCode])+Math.Max(0,-result.Entries[releaseCode]);var released=Math.Max(0,result.Entries[releaseCode])+Math.Max(0,-result.Entries[retainCode]);
    var releases=reserveCalculator.Release(source,kind,released,s,r.ReserveEventDate,u.Id,now,Precision(c));foreach(var row in releases)s.Releases.Add(row);
    if(retained>0)
    {
     var config=c.ContractTreatyProp.Reserves.SingleOrDefault(x=>x.Kind==kind);Require(config is not null,"Configure the "+kind+" reserve release timing before retaining reserves.");var breakdown=result.Reserves.SingleOrDefault(x=>x.Kind==kind);
     s.Retentions.Add(new(){Kind=kind,BaseAmount=breakdown?.BaseAmount,RatePct=config.RatePct??0,CalculatedAmount=breakdown?.CalculatedAmount,OriginalAmount=retained,ValueSource=r.ManualOverrides.Contains(retainCode)||result.Entries[releaseCode]<0?"ManuallyOverridden":"Calculated",IsAt100Percent=r.IsAt100Percent,ReleaseTiming=config.ReleaseTiming,DueStatementNumber=config.ReleaseTiming=="NextStatement"?s.Number+1:null,DuePeriodStart=config.ReleaseTiming=="SamePeriodNextYear"?SafeYear(s.PeriodStart,1):null,RetainedOn=r.ReserveEventDate,InterestPct=config.InterestPct,TaxPct=config.TaxPct,CreatedAt=now,CreatedBy=u.Id});
    }
   }
   // Record manual interest/tax overrides without losing their reference rates or retention links.
   if(s.Releases.Count>0){var rows=s.Releases.ToArray();if(r.ManualOverrides.Contains("InterestOnReserve")){for(var i=0;i<rows.Length;i++){rows[i].InterestAmount=i==0?result.Entries["InterestOnReserve"]:0;rows[i].ValueSource="ManuallyOverridden";}}if(r.ManualOverrides.Contains("Tax")){for(var i=0;i<rows.Length;i++){rows[i].TaxAmount=i==0?result.Entries["Tax"]:0;rows[i].ValueSource="ManuallyOverridden";}}}
   deficitCalculator.Expire(c.ContractTreatyProp.Deficits,s.PeriodEnd,u.Id,now);
   if(result.Profit is not null){deficitCalculator.Consume(c.ContractTreatyProp.Deficits,result.Profit.DeficitApplied,s,u.Id,now);if(result.Profit.NewDeficit>0)c.ContractTreatyProp.Deficits.Add(deficitCalculator.Create(result.Profit.NewDeficit,s,c.ContractTreatyProp.DeficitYears,c.ContractTreatyProp.DeficitUnlimited,u.Id,now));}
  }
  s.UpdatedAt=now;s.UpdatedBy=u.Id;return Task.CompletedTask;
 },ct);
 private static DateOnly SafeYear(DateOnly date,int years){try{return date.AddYears(years);}catch(ArgumentOutOfRangeException){throw new PropCalculationException("The reserve release date exceeds the supported calendar.");}}
 public Task<ServiceResult<PropContractResponse>> RecordClosing(int id,int statementId,PropClosingRequest r,CancellationToken ct)=>Update(id,true,r.Version,(c,u)=>{
  var s=Statement(c,statementId);Require(s.Status=="Submitted","Only a submitted statement can receive its closing.",409);Require(!s.ReinsurerClosings.Any(x=>x.IsActive),"Closing drafts already exist for this statement.",409);Require(!string.IsNullOrWhiteSpace(r.PremiumReference)&&r.PremiumReference.Length<=100,"Enter the actual premium reference (maximum 100 characters).");Require(r.IssueDate!=default,"Closing issue date is required.");Require(s.AmountAt100Percent.HasValue,"A positive share is required to convert share-level statement amounts for closing.");
  var confirmed=c.ContractPanels.Where(p=>p.Role=="Reinsurer"&&string.Equals(p.Status,"Confirmed",StringComparison.OrdinalIgnoreCase)).ToArray();Require(confirmed.Length>0,"At least one confirmed reinsurer is required.");Require(confirmed.All(p=>p.SignedSharePct.HasValue),"Confirmed panels require signed shares.");var now=DateTime.UtcNow;
  foreach(var p in confirmed)
  {
   var share=s.AppliedShareBasis=="Written"?p.WrittenSharePct:p.SignedSharePct;Require(share.HasValue,"The configured panel share is missing.");
   var other=ProportionalCalculations.Percent(p.OtherDeductions,share,Precision(c))??0;var line=closingCalculator.Calculate(s.AmountAt100Percent!.Value,share!.Value,p.BrokeragePct??2.5m,other,Precision(c));
   s.ReinsurerClosings.Add(new(){SourceType="ProportionalStatement",IdPanel=p.IdPanel,IdCounterparty=p.IdCounterparty,IdCurrency=c.IdCurrency!.Value,PartPct=share,PremiumSignedLine=line.PremiumSignedLine,Deductions=line.TotalDeductions,NetPremiumDue=line.NetPayable,NetPayableAmount=line.NetPayable,ProportionalBrokerageAmount=line.BrokerageAmount,ProportionalOtherDeductions=line.OtherDeductions,Description=r.PremiumReference.Trim()+" / statement "+s.Number,Status="Draft",SignatureStatus="Pending",IsActive=true,CreatedAt=now,CreatedBy=u.Id});
  }
  s.Status="Closed";s.PremiumReference=r.PremiumReference.Trim();s.ClosingIssueDate=r.IssueDate;s.UpdatedAt=now;s.UpdatedBy=u.Id;return Task.CompletedTask;
 },ct);
 public Task<ServiceResult<PropContractResponse>> ValidateClosing(int id,int statementId,int closingId,PropVersionRequest r,CancellationToken ct)=>Update(id,true,r.Version,(c,u)=>{
  var s=Statement(c,statementId);var line=s.ReinsurerClosings.SingleOrDefault(x=>x.RemittanceRef1==closingId&&x.IsActive)??throw new PropRuleException("Closing not found on this statement.",404);Require(!line.ProportionalValidated&&line.Status=="Draft","Only a draft can be validated.",409);Require(c.Status=="Bound","Bind the treaty before validating a reinsurer closing for payment.",409);Require(c.ContractPanels.Any(p=>p.IdPanel==line.IdPanel&&p.Status=="Confirmed"&&p.IdCounterparty==line.IdCounterparty),"The closing must belong to a confirmed panel on this contract.",409);line.ProportionalValidated=true;line.Status="ReadyForDisbursement";line.UpdatedAt=DateTime.UtcNow;line.UpdatedBy=u.Id;return Task.CompletedTask;
 },ct);
 public Task<ServiceResult<PropContractResponse>> Reminder(int id,int statementId,PropVersionRequest r,CancellationToken ct)=>Update(id,true,r.Version,async(c,u)=>{
  var s=Statement(c,statementId);Require(s.Status=="Submitted","Reminders are available only while the cedent closing is pending.",409);s.LastReminderAt=DateTime.UtcNow;s.UpdatedAt=DateTime.UtcNow;s.UpdatedBy=u.Id;await repository.NotifyBackOfficers(c,s,u.Id,ct);
 },ct);
}
