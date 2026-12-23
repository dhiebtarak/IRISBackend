namespace IRISBackend.Services;
public sealed class XolInstallmentReminderWorker(IServiceScopeFactory scopes,ILogger<XolInstallmentReminderWorker> logger):BackgroundService
{
 protected override async Task ExecuteAsync(CancellationToken stoppingToken)
 {
  while(!stoppingToken.IsCancellationRequested)
  {
   try{using var scope=scopes.CreateScope();await scope.ServiceProvider.GetRequiredService<XolInstallmentFollowupService>().SendDueAsync(DateTime.UtcNow,stoppingToken);}
   catch(OperationCanceledException)when(stoppingToken.IsCancellationRequested){break;}
   catch(Exception ex){logger.LogError(ex,"XOL installment reminder cycle failed.");}
   try{await Task.Delay(TimeSpan.FromMinutes(15),stoppingToken);}catch(OperationCanceledException){break;}
  }
 }
}
