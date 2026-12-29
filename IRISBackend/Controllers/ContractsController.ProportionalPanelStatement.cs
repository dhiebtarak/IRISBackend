using IRISBackend.Services;
using Microsoft.AspNetCore.Mvc;
namespace IRISBackend.Controllers;
public sealed partial class ContractsController
{
 [HttpGet("proportional/{id:int}/panels/{panelId:int}/statements/{statementId:int}")]
 public async Task<IActionResult> PropPanelStatement(int id,int panelId,int statementId,[FromServices]ProportionalContractService service,CancellationToken ct)=>FromServiceResult(await service.PanelStatement(id,panelId,statementId,ct));
 [HttpGet("proportional/{id:int}/panels/{panelId:int}/statements/{statementId:int}/excel")]
 public async Task<IActionResult> PropPanelStatementExcel(int id,int panelId,int statementId,[FromServices]ProportionalContractService service,CancellationToken ct)
 {var result=await service.ExportPanelStatement(id,panelId,statementId,ct);return result.Succeeded?File(result.Value!.Content,PropStatementExcelFile.ContentType,result.Value.FileName):FromServiceResult(result);}
}
