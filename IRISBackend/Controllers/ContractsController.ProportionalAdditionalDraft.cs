using IRISBackend.DTOs;
using IRISBackend.Services;
using Microsoft.AspNetCore.Mvc;

namespace IRISBackend.Controllers;

public sealed partial class ContractsController
{
    [HttpGet("proportional/{id:int}/statements/{statementId:int}/additional/preview")]
    public async Task<IActionResult> PreparePropAdditionalStatement(int id, int statementId,
        [FromServices] ProportionalContractService service, CancellationToken ct) =>
        FromServiceResult(await service.PrepareAdditionalStatement(id, statementId, ct));

    [HttpPost("proportional/{id:int}/statements/{statementId:int}/additional/calculate")]
    public async Task<IActionResult> CalculatePropAdditionalStatement(int id, int statementId,
        PropStatementRequest request, [FromServices] ProportionalContractService service, CancellationToken ct) =>
        FromServiceResult(await service.CalculateAdditionalStatement(id, statementId, request, ct));

    [HttpPost("proportional/{id:int}/statements/{statementId:int}/additional/save")]
    public async Task<IActionResult> SavePropAdditionalStatement(int id, int statementId,
        PropStatementRequest request, [FromServices] ProportionalContractService service, CancellationToken ct) =>
        FromServiceResult(await service.SaveAdditionalStatement(id, statementId, request, ct));
}
