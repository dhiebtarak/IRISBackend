using IRISBackend.DTOs;
using IRISBackend.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
namespace IRISBackend.Controllers;

public sealed partial class ContractsController
{
    [HttpPost("xol")]
    [Authorize(Policy = "Module:Contracts")]
    public async Task<IActionResult> CreateXol([FromBody] XolContractRequest request, [FromServices] IXolContractService service, CancellationToken ct) => FromServiceResult(await service.SaveAsync(null, request, ct));
    [HttpGet("xol/{contractId:int}")]
    public async Task<IActionResult> GetXol(int contractId, [FromServices] IXolContractService service, CancellationToken ct) => FromServiceResult(await service.GetAsync(contractId, ct));
    [HttpPut("xol/{contractId:int}")]
    [Authorize(Policy = "Module:Contracts")]
    public async Task<IActionResult> UpdateXol(int contractId, [FromBody] XolContractRequest request, [FromServices] IXolContractService service, CancellationToken ct) => FromServiceResult(await service.SaveAsync(contractId, request, ct));
    [HttpGet("xol/{contractId:int}/layers")]
    public async Task<IActionResult> XolLayers(int contractId, [FromServices] IXolContractService service, CancellationToken ct) { var result = await service.GetAsync(contractId, ct); return result.Succeeded ? Ok(result.Value!.Layers) : FromServiceResult(result); }
    [HttpPost("xol/{contractId:int}/layers")]
    [Authorize(Policy = "Module:Contracts")]
    public async Task<IActionResult> AddXolLayer(int contractId, [FromBody] XolLayerRequest request, [FromServices] IXolContractService service, CancellationToken ct) => FromServiceResult(await service.ChangeLayerAsync(contractId, null, request, false, ct));
    [HttpPut("xol/{contractId:int}/layers/{layerId:int}")]
    [Authorize(Policy = "Module:Contracts")]
    public async Task<IActionResult> EditXolLayer(int contractId, int layerId, [FromBody] XolLayerRequest request, [FromServices] IXolContractService service, CancellationToken ct) => FromServiceResult(await service.ChangeLayerAsync(contractId, layerId, request, false, ct));
    [HttpDelete("xol/{contractId:int}/layers/{layerId:int}")]
    [Authorize(Policy = "Module:Contracts")]
    public async Task<IActionResult> RemoveXolLayer(int contractId, int layerId, [FromQuery] long version, [FromServices] IXolContractService service, CancellationToken ct) => FromServiceResult(await service.ChangeLayerAsync(contractId, layerId, new() { Id = layerId, Version = version }, true, ct));
    [HttpGet("xol/{contractId:int}/layers/{layerId:int}/installments")]
    public async Task<IActionResult> XolInstallments(int contractId, int layerId, [FromServices] IXolContractService service, CancellationToken ct)
    {
        var result = await service.GetAsync(contractId, ct); if (!result.Succeeded) return FromServiceResult(result);
        var layer = result.Value!.Layers.SingleOrDefault(l => l.Id == layerId); return layer is null ? NotFound(new { message = "Layer not found on this contract." }) : Ok(layer.Installments);
    }
}
