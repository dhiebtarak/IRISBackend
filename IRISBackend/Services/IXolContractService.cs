using IRISBackend.DTOs;
namespace IRISBackend.Services;
public interface IXolContractService
{
    Task<ServiceResult<XolContractResponse>> ApplyAdjustmentAsync(int id, int layerId, XolAdjustmentRequest request, CancellationToken ct);
    Task<ServiceResult<XolContractResponse>> ActivateLayerAsync(int id,int layerId,long version,CancellationToken ct);
    Task<ServiceResult<XolContractResponse>> UpdateParticipationAsync(int id, XolParticipationRequest request, CancellationToken ct);
    Task<ServiceResult<XolContractResponse>> ReadyAsync(int id, long version, CancellationToken ct);
    Task<ServiceResult<XolContractResponse>> GetAsync(int id, CancellationToken ct);
    Task<ServiceResult<XolContractResponse>> SaveAsync(int? id, XolContractRequest request, CancellationToken ct);
    Task<ServiceResult<XolContractResponse>> ChangeLayerAsync(int contractId, int? layerId, XolLayerRequest? input, bool remove, CancellationToken ct);
}
