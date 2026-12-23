using IRISBackend.DTOs;
namespace IRISBackend.Services;
public interface IXolContractService
{
    Task<ServiceResult<XolContractResponse>> GetAsync(int id, CancellationToken ct);
    Task<ServiceResult<XolContractResponse>> SaveAsync(int? id, XolContractRequest request, CancellationToken ct);
    Task<ServiceResult<XolContractResponse>> ChangeLayerAsync(int contractId, int? layerId, XolLayerRequest? input, bool remove, CancellationToken ct);
}
