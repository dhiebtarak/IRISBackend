using IRISBackend.Models;
using Microsoft.EntityFrameworkCore;
namespace IRISBackend.Services;
/// <summary>Repeats reminders after an explicit first reminder. The initial overdue basis is pending PO confirmation.</summary>
public sealed class ProportionalClosingReminderService(IServiceScopeFactory scopes,ILogger<ProportionalClosingReminderService> logger):BackgroundService
{
 protected override async Task ExecuteAsync(CancellationToken stoppingToken)
 {
  using var timer=new PeriodicTimer(TimeSpan.FromHours(1));
  while(await timer.WaitForNextTickAsync(stoppingToken))
  {
   try{using var scope=scopes.CreateScope();await Dispatch(scope.ServiceProvider.GetRequiredService<IRISBackendContext>(),DateTime.UtcNow,stoppingToken);}
   catch(OperationCanceledException)when(stoppingToken.IsCancellationRequested){return;}
   catch(Exception error){logger.LogError(error,"Proportional closing reminder scan failed; no reminder marked successful.");}
  }
 }
 public static async Task Dispatch(IRISBackendContext db,DateTime now,CancellationToken ct)
 {
  await using var transaction=await db.Database.BeginTransactionAsync(System.Data.IsolationLevel.Serializable,ct);
  var pending=await db.Set<PropStatement>().Include(s=>s.Terms).ThenInclude(t=>t.IdContractNavigation)
   .Where(s=>s.Status=="Submitted"&&s.LastReminderAt!=null&&s.ReminderIntervalDays>0).ToListAsync(ct);
  var recipients=await db.AspNetUsers.Where(u=>u.Position!=null&&u.Position.Trim().ToLower()=="back officer").Select(u=>u.Id).ToArrayAsync(ct);
  foreach(var statement in pending.Where(s=>s.LastReminderAt!.Value.AddDays(s.ReminderIntervalDays)<=now))
  {
   var contract=statement.Terms.IdContractNavigation;if(!contract.IsCurrent||contract.Status is "Cancelled" or "Expired")continue;
   foreach(var user in recipients)db.Notifications.Add(new(){RecipientUserId=user,RecipientRole="Back Officer",NotificationType="ProportionalClosingReminder",Title="Treaty closing follow-up",Message=$"{contract.Umr}: statement {statement.Number} is awaiting its cedent closing.",EntityType="PROP_STATEMENT",EntityId=statement.Id,TargetRoute=$"/workspace/reassurance/back-officer/contracts/proportional/{contract.IdContract}",CreatedAt=now,CreatedBy="ProportionalReminderService"});
   statement.LastReminderAt=now;statement.UpdatedAt=now;statement.UpdatedBy="ProportionalReminderService";
  }
  await db.SaveChangesAsync(ct);await transaction.CommitAsync(ct);
 }
}
