using IRISBackend.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
namespace IRISBackend.Controllers;
[ApiController,Route("api/xol-installments"),Authorize(Roles=IdentityRoles.Employee,Policy="Module:BackOffice")]
public sealed class XolInstallmentFollowupController(XolInstallmentFollowupService service):ApiControllerBase
{
 [HttpGet] public async Task<IActionResult> List(string? search,string? status,string? currency,int page=1,int pageSize=25,CancellationToken ct=default)=>FromServiceResult(await service.ListAsync(search,status,currency,page,pageSize,ct));
 [HttpPost("{id:int}/remind")]public async Task<IActionResult> Remind(int id,[FromBody] XolReminderRequest request,CancellationToken ct)=>FromServiceResult(await service.SendAsync(id,request.IntervalDays,ct));
}
public sealed record XolReminderRequest(int IntervalDays=15);
