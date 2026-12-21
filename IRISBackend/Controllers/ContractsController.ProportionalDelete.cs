using IRISBackend.DTOs;
using IRISBackend.Services;
using Microsoft.AspNetCore.Mvc;

namespace IRISBackend.Controllers;

public sealed partial class ContractsController
{
    [HttpDelete("proportional/{id:int}/statements/{statementId:int}")]
    public async Task<IActionResult> DeletePropStatement(int id, int statementId,
        [FromBody] PropVersionRequest request, [FromServices] ProportionalContractService service,
        CancellationToken ct) =>
        FromServiceResult(await service.DeleteStatement(id, statementId, request, ct));
}
