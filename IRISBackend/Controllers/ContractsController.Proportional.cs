using IRISBackend.DTOs;using IRISBackend.Services;using Microsoft.AspNetCore.Mvc;
namespace IRISBackend.Controllers;
public sealed partial class ContractsController
{
 [HttpPost("proportional")] public async Task<IActionResult> CreateProportional(PropContractRequest r,[FromServices]ProportionalContractService s,CancellationToken ct)=>FromServiceResult(await s.Save(null,r,ct));
 [HttpPut("proportional/{id:int}")] public async Task<IActionResult> UpdateProportional(int id,PropContractRequest r,[FromServices]ProportionalContractService s,CancellationToken ct)=>FromServiceResult(await s.Save(id,r,ct));
 [HttpGet("proportional/{id:int}")] public async Task<IActionResult> GetProportional(int id,[FromServices]ProportionalContractService s,CancellationToken ct)=>FromServiceResult(await s.Get(id,ct));
 [HttpPost("proportional/preview")] public async Task<IActionResult> PreviewProportional(PropContractRequest r,[FromServices]ProportionalContractService s,CancellationToken ct)=>FromServiceResult(await s.Preview(r,ct));
 [HttpPost("proportional/{id:int}/panels/preview")] public async Task<IActionResult> PreviewPropPanel(int id,ContractPanelRequestDto r,[FromServices]ProportionalContractService s,CancellationToken ct)=>FromServiceResult(await s.PreviewPanel(id,r,ct));
 [HttpPost("proportional/{id:int}/frequency/preview")] public async Task<IActionResult> PreviewPropFrequency(int id,PropFrequencyRequest r,[FromServices]ProportionalContractService s,CancellationToken ct)=>FromServiceResult(await s.PreviewFrequency(id,r,ct));
 [HttpPut("proportional/{id:int}/frequency")] public async Task<IActionResult> SavePropFrequency(int id,PropFrequencyRequest r,[FromServices]ProportionalContractService s,CancellationToken ct)=>FromServiceResult(await s.SaveFrequency(id,r,ct));
 [HttpPut("proportional/{id:int}/reserves")] public async Task<IActionResult> SavePropReserves(int id,PropReservesRequest r,[FromServices]ProportionalContractService s,CancellationToken ct)=>FromServiceResult(await s.SaveReserves(id,r,ct));
 [HttpPut("proportional/{id:int}/profit-commission")] public async Task<IActionResult> SavePropProfit(int id,PropProfitRequest r,[FromServices]ProportionalContractService s,CancellationToken ct)=>FromServiceResult(await s.SaveProfit(id,r,ct));
 [HttpPost("proportional/{id:int}/ready")] public async Task<IActionResult> ReadyProp(int id,PropVersionRequest r,[FromServices]ProportionalContractService s,CancellationToken ct)=>FromServiceResult(await s.Ready(id,r,ct));

 [HttpGet("proportional/closings/follow-up")]public async Task<IActionResult> PropFollowUps([FromQuery]string? search,[FromQuery]string? status,[FromQuery]int page,[FromServices]ProportionalContractService s,CancellationToken ct)=>FromServiceResult(await s.FollowUps(search,status,page==0?1:page,ct));
 [HttpGet("proportional/statement-items")]public IActionResult PropStatementItems()=>Ok(StatementCalculationService.Items);
 [HttpPost("proportional/{id:int}/statements/{statementId:int}/additional")]public async Task<IActionResult> AddPropStatement(int id,int statementId,PropAdditionalStatementRequest r,[FromServices]ProportionalContractService s,CancellationToken ct)=>FromServiceResult(await s.AddStatement(id,statementId,r,ct));
 [HttpPost("proportional/{id:int}/statements/{statementId:int}/calculate")]public async Task<IActionResult> CalculatePropStatement(int id,int statementId,PropStatementRequest r,[FromServices]ProportionalContractService s,CancellationToken ct)=>FromServiceResult(await s.CalculateStatement(id,statementId,r,ct));
 [HttpPut("proportional/{id:int}/statements/{statementId:int}")]public async Task<IActionResult> SavePropStatement(int id,int statementId,PropStatementRequest r,[FromServices]ProportionalContractService s,CancellationToken ct)=>FromServiceResult(await s.SaveStatement(id,statementId,r,ct));
 [HttpPost("proportional/{id:int}/statements/{statementId:int}/closing")]public async Task<IActionResult> RecordPropClosing(int id,int statementId,PropClosingRequest r,[FromServices]ProportionalContractService s,CancellationToken ct)=>FromServiceResult(await s.RecordClosing(id,statementId,r,ct));
 [HttpPost("proportional/{id:int}/statements/{statementId:int}/reminder")]public async Task<IActionResult> RemindPropClosing(int id,int statementId,PropVersionRequest r,[FromServices]ProportionalContractService s,CancellationToken ct)=>FromServiceResult(await s.Reminder(id,statementId,r,ct));
 [HttpPost("proportional/{id:int}/statements/{statementId:int}/closings/{closingId:int}/validate")]public async Task<IActionResult> ValidatePropClosing(int id,int statementId,int closingId,PropVersionRequest r,[FromServices]ProportionalContractService s,CancellationToken ct)=>FromServiceResult(await s.ValidateClosing(id,statementId,closingId,r,ct));
}
