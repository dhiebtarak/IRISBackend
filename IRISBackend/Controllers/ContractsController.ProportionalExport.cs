using IRISBackend.Services;
using Microsoft.AspNetCore.Mvc;

namespace IRISBackend.Controllers;

public sealed partial class ContractsController
{
    [HttpGet("proportional/{id:int}/statements/{statementId:int}/excel")]
    public async Task<IActionResult> ExportPropStatement(int id, int statementId,
        [FromServices] ProportionalContractService service, CancellationToken ct)
    {
        var result = await service.ExportStatement(id, statementId, ct);
        return result.Succeeded
            ? File(result.Value!.Content, PropStatementExcelFile.ContentType, result.Value.FileName)
            : FromServiceResult(result);
    }
}
