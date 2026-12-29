using IRISBackend.DTOs;
using IRISBackend.Models;
using Microsoft.EntityFrameworkCore;
namespace IRISBackend.Services;
public sealed record XolFollowupRow(int Id,int ContractId,string? Umr,string? Cedent,int Layer,int Sequence,int Installments,string Currency,
 [property:System.Text.Json.Serialization.JsonNumberHandling(System.Text.Json.Serialization.JsonNumberHandling.WriteAsString)] decimal? Amount,
 string Status,int OverdueDays,DateTime? LastReminderAt,int ReminderIntervalDays);
public sealed class XolInstallmentFollowupService(IRISBackendContext db,IUserService users,IHttpContextAccessor http)
{
 private async Task<bool> Allowed()=>http.HttpContext?.User.Identity?.IsAuthenticated==true && await users.GetCurrentUserAsync(http.HttpContext.User) is {Succeeded:true,Value: {} u}&&u.IsEnabled&&FrontOfficerAccessRules.IsBackOfficer(u);
 private IQueryable<XolInstallment> Current()=>db.Set<XolInstallment>().Where(i=>i.SettlementDate==null&&i.Layer.IsActive&&i.Layer.IdContractNavigation.IsCurrent&&i.Layer.IdContractNavigation.TypeOfBusiness=="XOL"&&i.Layer.IdContractNavigation.Status=="Bound"&&i.LayerId==(i.Layer.IdContractNavigation.XolTerms!.ActiveLayerId??i.Layer.IdContractNavigation.ContractTreatyNonprops.Where(l=>l.IsActive).OrderBy(l=>l.LayerNumber).Select(l=>l.IdContractNonprop).FirstOrDefault()));
 public async Task<ServiceResult<PagedResponseDto<XolFollowupRow>>> ListAsync(string? search,string? status,string? currency,int page,int pageSize,CancellationToken ct)
 {
  if(!await Allowed())return ServiceResult<PagedResponseDto<XolFollowupRow>>.Failure("Only enabled Back Officers may access installment follow-up.",statusCode:403);
  var today=DateOnly.FromDateTime(DateTime.UtcNow);var q=Current();
  if(!string.IsNullOrWhiteSpace(search)){search=search.Trim();q=q.Where(i=>i.Layer.IdContractNavigation.Umr.Contains(search)||i.Layer.IdContractNavigation.IdCounterpartyNavigation.Name.Contains(search));}
  if(!string.IsNullOrWhiteSpace(currency))q=q.Where(i=>i.Layer.IdContractNavigation.IdCurrencyNavigation.CurrencyCode==currency);
  if(status=="Overdue")q=q.Where(i=>i.ExpectedSettlementDate<today);
  else if(status=="Pending")q=q.Where(i=>i.ExpectedSettlementDate==null||i.ExpectedSettlementDate>=today);
  else if(!string.IsNullOrWhiteSpace(status))return ServiceResult<PagedResponseDto<XolFollowupRow>>.Failure("Unknown installment status.",statusCode:400);
  page=Math.Max(1,page);pageSize=Math.Clamp(pageSize,1,100);var count=await q.CountAsync(ct);
  var rows=await q.OrderBy(i=>i.ExpectedSettlementDate).ThenBy(i=>i.Id).Skip((page-1)*pageSize).Take(pageSize)
   .Select(i=>new {i.Id,i.Layer.IdContract,i.Layer.IdContractNavigation.Umr,Cedent=i.Layer.IdContractNavigation.IdCounterpartyNavigation.Name,Layer=i.Layer.LayerNumber,i.Sequence,Count=i.Layer.NbOfInstallments,Currency=i.Layer.IdContractNavigation.IdCurrencyNavigation.CurrencyCode,i.Amount,i.ExpectedSettlementDate,i.LastReminderAt,i.ReminderIntervalDays}).ToListAsync(ct);
  return ServiceResult<PagedResponseDto<XolFollowupRow>>.Success(new(){Items=rows.Select(i=>new XolFollowupRow(i.Id,i.IdContract,i.Umr,i.Cedent,i.Layer??0,i.Sequence,i.Count??0,i.Currency,i.Amount,XolCalculations.InstallmentStatus(i.ExpectedSettlementDate,null,today),i.ExpectedSettlementDate.HasValue?Math.Max(0,today.DayNumber-i.ExpectedSettlementDate.Value.DayNumber):0,i.LastReminderAt.HasValue?DateTime.SpecifyKind(i.LastReminderAt.Value,DateTimeKind.Utc):null,i.ReminderIntervalDays)).ToArray(),PageNumber=page,PageSize=pageSize,TotalCount=count,TotalPages=(int)Math.Ceiling(count/(double)pageSize)});
 }
 public async Task<ServiceResult<int>> SendAsync(int installmentId,int intervalDays,CancellationToken ct)
 {
  if(!await Allowed())return ServiceResult<int>.Failure("Only enabled Back Officers may send reminders.",statusCode:403);
  if(intervalDays is <1 or >365)return ServiceResult<int>.Failure("Reminder interval must be 1 to 365 days.",statusCode:400);
  return await SendCore(installmentId,intervalDays,DateTime.UtcNow,ct);
 }
 public Task<ServiceResult<int>> SendDueAsync(DateTime utcNow,CancellationToken ct)=>SendCore(null,null,DateTime.SpecifyKind(utcNow,DateTimeKind.Utc),ct);
 private async Task<ServiceResult<int>> SendCore(int? id,int? interval,DateTime now,CancellationToken ct)
 {
  await using var tx=await db.Database.BeginTransactionAsync(System.Data.IsolationLevel.Serializable,ct);
  await db.Database.ExecuteSqlRawAsync("DECLARE @r int; EXEC @r=sys.sp_getapplock @Resource=N'IRIS_XOL_INSTALLMENT_REMINDERS',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000; IF @r<0 THROW 51000,'Reminder operation is busy.',1;",ct);
  var query=Current().Include(i=>i.Layer).ThenInclude(l=>l.IdContractNavigation);
  var candidates=await (id.HasValue?query.Where(i=>i.Id==id):query.Where(i=>i.LastReminderAt!=null)).ToListAsync(ct);
  if(id.HasValue&&candidates.Count==0)return ServiceResult<int>.Failure("Unpaid installment on the current Bound layer was not found.",statusCode:404);
  var recipients=await db.AspNetUsers.AsNoTracking().Include(u=>u.AspNetUserClaims).Include(u=>u.Roles).Where(u=>!u.LockoutEnabled||u.LockoutEnd==null||u.LockoutEnd<=new DateTimeOffset(now)).ToListAsync(ct);
  var back=recipients.Where(u=>FrontOfficerAccessRules.IsBackOfficer(new(){Id=u.Id,Department=u.Department,Position=u.Position,Roles=u.Roles.Select(r=>r.Name).ToArray(),ModuleAssignmentsConfigured=u.AspNetUserClaims.Any(c=>c.ClaimType==ModuleAccessCatalog.ConfigurationClaimType),Modules=u.AspNetUserClaims.Where(c=>c.ClaimType==ModuleAccessCatalog.ClaimType).Select(c=>c.ClaimValue).ToArray()})).ToArray();
  if(back.Length==0)return ServiceResult<int>.Failure("No enabled Back Officer can receive reminders.",statusCode:409);
  var count=0;
  foreach(var i in candidates)
  {
   // Catch up once after downtime; do not flood users with one alert per missed interval.
   if(i.LastReminderAt.HasValue&&i.LastReminderAt.Value.AddDays(i.ReminderIntervalDays)>now){if(id.HasValue)return ServiceResult<int>.Failure("A reminder was already sent within the configured interval.",statusCode:409);continue;}
   var c=i.Layer.IdContractNavigation;
   foreach(var recipient in back)db.Notifications.Add(new(){RecipientUserId=recipient.Id,RecipientRole="Back Officer",NotificationType="XolInstallmentReminder",Title="XOL installment reminder",Message=$"{c.Umr}: layer {i.Layer.LayerNumber}, installment {i.Sequence} of {i.Layer.NbOfInstallments} is unpaid.",EntityType="XOL_INSTALLMENT",EntityId=i.Id,TargetRoute=$"/workspace/reassurance/back-officer/contracts/xol/{c.IdContract}",CreatedAt=now});
   i.LastReminderAt=now;if(interval.HasValue)i.ReminderIntervalDays=interval.Value;count++;
  }
  await db.SaveChangesAsync(ct);await tx.CommitAsync(ct);return ServiceResult<int>.Success(count);
 }
}
