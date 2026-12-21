using AutoMapper;using FluentValidation;using IRISBackend.DTOs;using IRISBackend.Models;using IRISBackend.Repositories;using Microsoft.EntityFrameworkCore;using Microsoft.Data.SqlClient;using System.Text.Json;
namespace IRISBackend.Services;
public sealed class PropRuleException(string message,int status=400,IEnumerable<string>? errors=null):Exception(message){public int Status{get;}=status;public IEnumerable<string>? Errors{get;}=errors;}
public sealed partial class ProportionalContractService(ProportionalRepository repository,IContractRepository contracts,IReferenceDataRepository references,ICoverageSelectionService coverage,IContractUmrGenerator umr,IUserService users,IHttpContextAccessor http,IValidator<PropContractRequest> validator,IMapper mapper,StatementFrequencyCalculator frequency,StatementCalculationService calculations,ReserveCalculationService reserveCalculator,DeficitCarryForwardService deficitCalculator,ReinsurerClosingCalculationService closingCalculator)
{
 private static void Require([System.Diagnostics.CodeAnalysis.DoesNotReturnIf(false)] bool test,string message,int status=400){if(!test)throw new PropRuleException(message,status);}
 private static int Precision(Contract c)=>Math.Clamp(c.IdCurrencyNavigation?.DecimalPlaces??2,0,4);
 private async Task<ServiceResult<T>> Run<T>(int? id,bool mutate,bool back,long? version,Func<Contract,UserProfileResponseDto,Task<T>> action,string? kind=null,CancellationToken ct=default)
 {
  if(http.HttpContext?.User.Identity?.IsAuthenticated!=true)return ServiceResult<T>.Failure("Authentication required.",statusCode:401);
  var user=await users.GetCurrentUserAsync(http.HttpContext.User);if(!user.Succeeded)return ServiceResult<T>.Failure(user.Error!.Message,statusCode:user.StatusCode);
  var u=user.Value!;if(!u.IsEnabled||!(mutate?(back?FrontOfficerAccessRules.IsBackOfficer(u):FrontOfficerAccessRules.IsFrontOfficer(u)):FrontOfficerAccessRules.IsFrontOrBackOfficer(u)))return ServiceResult<T>.Failure("This operation is not permitted.",statusCode:403);
  await using var transaction=mutate?await contracts.BeginTransactionAsync(ct):null;
  try
  {
   Contract? c=id.HasValue?await repository.Get(id.Value,ct):new Contract{TypeOfBusiness=kind=="Surplus"?ContractTypeNames.TreatyProportionalSurplus:ContractTypeNames.TreatyProportionalQuotaShare,Status="Draft",IdUser=u.Id,CreatedBy=u.Id,CreatedAt=DateTime.UtcNow,CreationDate=DateOnly.FromDateTime(DateTime.UtcNow),IsCurrent=true,ContractTreatyProp=new ContractTreatyProp{CreatedAt=DateTime.UtcNow,CreatedBy=u.Id}};
   if(c is null)throw new PropRuleException("Contract not found.",404);
   Require(c.ContractTreatyProp is not null&&c.TypeOfBusiness is ContractTypeNames.TreatyProportionalQuotaShare or ContractTypeNames.TreatyProportionalSurplus,"This is not a Proportional contract.",409);
   Require(FrontOfficerAccessRules.IsBackOfficer(u)||c.IdUser==u.Id,"This contract belongs to another Front Officer.",403);
   if(mutate){Require(c.Status is not "Cancelled" and not "Expired","This contract is not active.",409);if(id.HasValue)Require(version==c.ContractTreatyProp.Version,"The contract changed. Reload before saving.",409);}
   var result=await action(c,u);
   if(mutate){c.ContractTreatyProp.Version++;c.ContractTreatyProp.UpdatedAt=DateTime.UtcNow;c.ContractTreatyProp.UpdatedBy=u.Id;c.UpdatedAt=DateTime.UtcNow;c.UpdatedBy=u.Id;await repository.Save(ct);await transaction!.CommitAsync(ct);}
   return ServiceResult<T>.Success(result);
  }
  catch(PropRuleException e){return ServiceResult<T>.Failure(e.Message,e.Errors,e.Status);}
  catch(PropCalculationException e){return ServiceResult<T>.Failure(e.Message,statusCode:400);}
  catch(DbUpdateConcurrencyException){return ServiceResult<T>.Failure("Concurrent update. Reload before retrying.",statusCode:409);}
  catch(DbUpdateException e)when(e.InnerException is SqlException{Number:2601 or 2627}){return ServiceResult<T>.Failure("A conflicting statement, closing or UMR already exists.",statusCode:409);}
  catch(SqlException e)when(e.Number==1205){return ServiceResult<T>.Failure("Concurrent update. Reload and retry.",statusCode:409);}
 }
 public async Task<ServiceResult<IReadOnlyList<PropFollowUpDto>>> FollowUps(string? search,string? status,int page,CancellationToken ct)
 {
  if(http.HttpContext?.User.Identity?.IsAuthenticated!=true)return ServiceResult<IReadOnlyList<PropFollowUpDto>>.Failure("Authentication required.",statusCode:401);
  var profile=await users.GetCurrentUserAsync(http.HttpContext.User);if(!profile.Succeeded||!profile.Value!.IsEnabled||!FrontOfficerAccessRules.IsBackOfficer(profile.Value))return ServiceResult<IReadOnlyList<PropFollowUpDto>>.Failure("Back Officer access required.",statusCode:403);
  if(page<1||page>100000)return ServiceResult<IReadOnlyList<PropFollowUpDto>>.Failure("Invalid page.");
  var query=repository.Contracts.AsNoTracking().Where(c=>c.IsCurrent&&c.ContractTreatyProp!=null&&c.Status!="Cancelled"&&c.Status!="Expired");
  if(!string.IsNullOrWhiteSpace(search)){var term=search.Trim();query=query.Where(c=>(c.Name!=null&&c.Name.Contains(term))||(c.Umr!=null&&c.Umr.Contains(term))||c.IdCounterpartyNavigation!.Name.Contains(term));}
  var statements=query.SelectMany(c=>c.ContractTreatyProp.Statements.Where(s=>(s.Status=="Submitted"||s.Status=="Closed")&&(string.IsNullOrEmpty(status)||s.Status==status)).Select(s=>new {ContractId=c.IdContract,Contract=c.Name,c.Umr,Cedent=c.IdCounterpartyNavigation!.Name,Currency=c.IdCurrencyNavigation!.CurrencyCode,StatementId=s.Id,s.Number,ExpectedAmount=s.ShareAmount,s.Status,LastReminder=s.LastReminderAt}));
  var rows=await statements.OrderBy(s=>s.ContractId).ThenBy(s=>s.Number).Skip((page-1)*50).Take(50).ToArrayAsync(ct);
  return ServiceResult<IReadOnlyList<PropFollowUpDto>>.Success(rows.Select(s=>new PropFollowUpDto(s.ContractId,s.Contract,s.Umr,s.Cedent,s.Currency,s.StatementId,s.Number,s.ExpectedAmount,s.Status,null,s.LastReminder)).ToArray());
 }
 public Task<ServiceResult<PropContractResponse>> Get(int id,CancellationToken ct)=>Run(id,false,false,null,(c,u)=>Task.FromResult(Response(c,u)),ct:ct);
 public async Task<ServiceResult<PropContractResponse>> Save(int? id,PropContractRequest r,CancellationToken ct)
 {
  if(r.Kind=="QuotaShare")r.RetentionPct=ProportionalCalculations.QuotaShareRetention(r);
  var valid=await validator.ValidateAsync(r,ct);if(!valid.IsValid)return ServiceResult<PropContractResponse>.Failure("Contract validation failed.",valid.Errors.Select(e=>e.PropertyName+": "+e.ErrorMessage));
  var saved=await Run(id,true,false,r.Version,async(c,u)=>{
   Require(c.Status is "Draft" or "ReadyForPlacement" or "PlacementInProgress","Bound contracts cannot be modified.",409);
   var t=c.ContractTreatyProp;Require(!t.Statements.Any(s=>s.ReceivingDate.HasValue),"Contract terms are locked after a statement is submitted.",409);var oldKind=c.TypeOfBusiness==ContractTypeNames.TreatyProportionalSurplus?"Surplus":"QuotaShare";Require(oldKind==r.Kind,"The treaty type cannot be changed.",409);
   if(r.CounterpartyId.HasValue)Require(await references.GetActiveCedentByIdAsync(r.CounterpartyId.Value,ct)is not null,"Select an active cedent.");
   var currencyPrecision=Precision(c);if(r.CurrencyId.HasValue){var currency=await references.GetActiveCurrencyByIdAsync(r.CurrencyId.Value,ct);Require(currency is not null,"Select an active currency.");currencyPrecision=Math.Clamp(currency.DecimalPlaces??2,0,4);}
   if(t.Statements.Count>0)Require(c.InceptionDate==r.InceptionDate&&c.ExpiryDate==r.ExpiryDate&&t.ShareBasis==r.ShareBasis&&c.IdCurrency==r.CurrencyId,"Period, currency and share basis cannot change after statements are configured.",409);
   CoverageSelectionPlan? plan=null;if(r.CoverageSelection is not null){var selection=await coverage.ValidateTreatyAsync(r.CoverageSelection,ct);if(!selection.Succeeded)throw new PropRuleException(selection.Error!.Message,selection.StatusCode,selection.Error.Errors);plan=selection.Value;}
   c.Name=r.Name?.Trim();c.IdCounterparty=r.CounterpartyId;c.IdCurrency=r.CurrencyId;c.InceptionDate=r.InceptionDate;c.ExpiryDate=r.ExpiryDate;c.ReceptionDate=r.ReceptionDate;c.MemoText=r.Memo;c.WrittenSharePctCedent=r.WrittenSharePct;c.SignedSharePctCedent=r.SignedSharePct;
   if(r.Kind=="Surplus"){var resolved=ProportionalCalculations.ResolveSurplus(r,currencyPrecision);r.CedentRetention=resolved.Retention;r.MaximumCession=resolved.Cession;r.NumberOfSurplusLines=resolved.Lines;}
   t.Capacity=ProportionalCalculations.Summary(r,currencyPrecision).Capacity;t.Epi=r.Epi;t.LimitOfLiability=r.LimitOfLiability;t.CommissionPct=r.StartingCommissionPct;t.SlidingScaleApplicable=r.CommissionType=="SlidingScale";t.CommissionCalculationBasis=r.CommissionType;t.CommissionMinPct=t.SlidingScaleApplicable?r.MinimumCommissionPct:null;t.CommissionMaxPct=t.SlidingScaleApplicable?r.MaximumCommissionPct:null;t.LossRatioMinPct=t.SlidingScaleApplicable?r.MinimumLossRatioPct:null;t.LossRatioMaxPct=t.SlidingScaleApplicable?r.MaximumLossRatioPct:null;t.ShareBasis=r.ShareBasis;t.PremiumBase=r.PremiumBase;t.ClaimReserveBase=r.ClaimReserveBase;t.LossRatioBase=r.LossRatioBase;
   if(r.Kind=="QuotaShare"){t.ContractTreatyPropQuotaShare??=new();t.ContractTreatyPropQuotaShare.RetentionPct=r.RetentionPct;t.ContractTreatyPropQuotaShare.CessionPct=r.CessionPct;}
   else{t.ContractTreatyPropSurplu??=new();var s=t.ContractTreatyPropSurplu;s.CedantRetentionAmount=r.CedentRetention;s.MaxCessionAmount=r.MaximumCession;s.LimitCapacity=r.LimitCapacity;s.CoInsurancePct=r.CoInsurancePct;s.NbSurplusLines=r.NumberOfSurplusLines;}
   if(!r.SaveDraft&&string.IsNullOrEmpty(c.Umr)){Require(plan is not null,"Select a coverage before generating a UMR.");var number=await umr.GenerateAsync(r.Kind,r.InceptionDate!.Value,plan!,ct);if(!number.Succeeded)throw new PropRuleException(number.Error!.Message,number.StatusCode);c.Umr=number.Value;}
   // Existing placement infrastructure reads these shared financial fields.
   c.GrossPremium=t.Epi;c.CedentCommission=t.CommissionPct;c.NetPremiumCedent=t.Epi.HasValue?t.Epi-ProportionalCalculations.Percent(t.Epi,t.CommissionPct??0,currencyPrecision):null;
   if(c.ContractPanels.Count>0){var errors=new PremiumCalculationService().RecalculatePanels(c,currencyPrecision);if(errors.Count>0)throw new PropRuleException("Placement values are invalid.",400,errors);}
   if(!id.HasValue)await contracts.AddAsync(c,ct);await repository.Save(ct);
   await coverage.ReplaceSelectionsAsync(c.IdContract,plan??new CoverageSelectionPlan(),u.Id,DateTime.UtcNow,ct);
   return c.IdContract;
  },r.Kind,ct);
  return saved.Succeeded?await Get(saved.Value,ct):ServiceResult<PropContractResponse>.Failure(saved.Error!.Message,saved.Error.Errors,saved.StatusCode);
 }
 public Task<ServiceResult<PropPanelOverviewDto>> PreviewPanel(int id,ContractPanelRequestDto r,CancellationToken ct)=>Run(id,false,false,null,(c,u)=>{
  foreach(var value in new[]{r.WrittenSharePct,r.SignedSharePct,r.BrokeragePct,r.OtherDeductionsPercentage})Require(!value.HasValue||value is >=0 and <=100,"Panel percentages must be between 0 and 100.");
  var panel=new ContractPanel{WrittenSharePct=r.WrittenSharePct,SignedSharePct=r.SignedSharePct,BrokeragePct=r.BrokeragePct,OtherDeductionsPercentage=r.OtherDeductionsPercentage};
  return Task.FromResult(ProportionalPanelOverviewCalculator.Calculate(Details(c),panel,[],Precision(c)));
 },ct:ct);
 public async Task<ServiceResult<PropFinancialSummary>> Preview(PropContractRequest r,CancellationToken ct)
 {r.SaveDraft=true;if(r.Kind=="QuotaShare")r.RetentionPct=ProportionalCalculations.QuotaShareRetention(r);var valid=await validator.ValidateAsync(r,ct);if(!valid.IsValid)return ServiceResult<PropFinancialSummary>.Failure("Invalid treaty values.",valid.Errors.Select(e=>e.ErrorMessage));var currency=r.CurrencyId.HasValue?await references.GetActiveCurrencyByIdAsync(r.CurrencyId.Value,ct):null;return ServiceResult<PropFinancialSummary>.Success(ProportionalCalculations.Summary(r,Math.Clamp(currency?.DecimalPlaces??2,0,4)));}
 private PropContractRequest Details(Contract c)
 {
  var t=c.ContractTreatyProp;var qs=t.ContractTreatyPropQuotaShare;var s=t.ContractTreatyPropSurplu;
  var main=c.ContractCoverageSelections.Where(x=>CoverageConstants.IsMainCoverLevel(x.IdCoverageItemNavigation.CoverageLevel)).OrderByDescending(x=>x.IsPrimary).ToArray();
  return new(){Version=t.Version,Kind=s is null?"QuotaShare":"Surplus",Name=c.Name,CounterpartyId=c.IdCounterparty,CurrencyId=c.IdCurrency,InceptionDate=c.InceptionDate,ExpiryDate=c.ExpiryDate,ReceptionDate=c.ReceptionDate,Memo=c.MemoText,Capacity=t.Capacity,LimitOfLiability=t.LimitOfLiability,Epi=t.Epi,RetentionPct=qs?.RetentionPct,CessionPct=qs?.CessionPct,CedentRetention=s?.CedantRetentionAmount,MaximumCession=s?.MaxCessionAmount,LimitCapacity=s?.LimitCapacity,CoInsurancePct=s?.CoInsurancePct,NumberOfSurplusLines=s?.NbSurplusLines,CommissionType=t.SlidingScaleApplicable?"SlidingScale":"Fixed",StartingCommissionPct=t.CommissionPct,MinimumCommissionPct=t.CommissionMinPct,MaximumCommissionPct=t.CommissionMaxPct,MinimumLossRatioPct=t.LossRatioMinPct,MaximumLossRatioPct=t.LossRatioMaxPct,WrittenSharePct=c.WrittenSharePctCedent,SignedSharePct=c.SignedSharePctCedent,ShareBasis=t.ShareBasis,PremiumBase=t.PremiumBase,ClaimReserveBase=t.ClaimReserveBase,LossRatioBase=t.LossRatioBase,CoverageSelection=main.Length==0?null:new(){PrimaryMainCoverId=main[0].IdCoverageItem,MainCoverId=main[0].IdCoverageItem,CoverageIds=main.Select(x=>x.IdCoverageItem).ToArray(),SectionIds=c.ContractCoverageSelections.Where(x=>x.IdCoverageItemNavigation.CoverageLevel=="SECTION").Select(x=>x.IdCoverageItem).ToArray(),ExtensionIds=c.ContractCoverageSelections.Where(x=>x.IdCoverageItemNavigation.CoverageLevel=="EXTENSION").Select(x=>x.IdCoverageItem).ToArray()}};
 }
 private PropContractResponse Response(Contract c,UserProfileResponseDto u)
 {
  var t=c.ContractTreatyProp;var detail=Details(c);
  return new(c.IdContract,c.Umr,c.Status,c.IdCounterpartyNavigation?.Name,c.IdCurrencyNavigation?.CurrencyCode,Precision(c),FrontOfficerAccessRules.IsFrontOfficer(u)&&c.IdUser==u.Id&&!t.Statements.Any(s=>s.ReceivingDate.HasValue)&&c.Status is "Draft" or "ReadyForPlacement" or "PlacementInProgress",FrontOfficerAccessRules.IsBackOfficer(u),detail,ProportionalCalculations.Summary(detail,Precision(c)),c.ContractCoverageSelections.Where(x=>CoverageConstants.IsMainCoverLevel(x.IdCoverageItemNavigation.CoverageLevel)).Select(x=>mapper.Map<XolCoverageDto>(x.IdCoverageItemNavigation)).ToArray(),c.ContractPanels.OrderBy(p=>p.IdPanel).Select(ContractPanelDtoMapper.Map).ToArray(),t.Frequency is null?null:mapper.Map<PropFrequencyRequest>(t.Frequency),t.Statements.OrderBy(s=>s.Number).Select(s=>StatementDto(c,s,FrontOfficerAccessRules.IsBackOfficer(u))).ToArray(),t.Reserves.Select(mapper.Map<PropReserveRequest>).ToArray(),t.PcApplicable?new(){Version=t.Version,RatePct=t.PcPct,ManagementExpensePct=t.PcExpenseLoading,MaximumLossRatioPct=t.PcLossRatioMax,CalculationPeriodMonths=(int?)t.PcCalculationPeriod,DeficitYears=t.DeficitYears,Unlimited=t.DeficitUnlimited}:null,c.ContractPanels.OrderBy(p=>p.IdPanel).Select(p=>ProportionalPanelOverviewCalculator.Calculate(detail,p,t.Statements,Precision(c))).ToArray());
 }
 private static PropStatementRequest? StatementInput(PropStatement s)=>string.IsNullOrEmpty(s.CalculationInputs)?null:JsonSerializer.Deserialize<PropStatementRequest>(s.CalculationInputs);
 private PropStatementDto StatementDto(Contract c,PropStatement s,bool isBackOfficer)=>new(s.Id,s.Number,s.PeriodStart,s.PeriodEnd,s.ExpectedStatementDate,s.ReceivingDate,s.DraftReceivingDate,s.ExpectedSettlementDate,s.SettledDate,s.Status,s.IsAt100Percent,s.AppliedShareBasis,s.AppliedSharePct,s.Balance,s.ShareAmount,s.LastReminderAt,s.ReminderIntervalDays,s.PremiumReference,s.ClosingIssueDate,s.AmountAt100Percent,string.IsNullOrEmpty(s.CalculationInputs)?null:JsonSerializer.Deserialize<PropStatementRequest>(s.CalculationInputs),string.IsNullOrEmpty(s.CalculationBreakdown)?null:JsonSerializer.Deserialize<StatementCalculationResult>(s.CalculationBreakdown),s.ReinsurerClosings.Where(r=>r.IsActive).Select(r=>new PropClosingDto(r.RemittanceRef1,r.IdPanel??0,c.ContractPanels.FirstOrDefault(p=>p.IdPanel==r.IdPanel)?.IdCounterpartyNavigation.Name??"",r.PartPct,r.PremiumSignedLine,r.ProportionalBrokeragePct??2.5m,r.ProportionalBrokerageAmount,r.ProportionalOtherDeductions,r.Deductions,r.NetPayableAmount,r.Status,r.ProportionalValidated)).ToArray(),StatementInput(s)?.UnderwritingYear??c.InceptionDate?.Year??s.PeriodStart.Year,StatementInput(s)?.StatementYear??s.PeriodEnd.Year,isBackOfficer&&StatementRevisionService.BlockReason(c,s) is null,StatementRevisionService.BlockReason(c,s),StatementInput(s)?.CorrectionOfStatementId,ProportionalStatementNumbering.DisplayNumber(c,s),isBackOfficer&&ProportionalStatementDeletion.BlockReason(c,s) is null,ProportionalStatementDeletion.BlockReason(c,s));
}
