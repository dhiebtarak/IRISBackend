using System.Text.Json.Serialization;
namespace IRISBackend.DTOs;

[JsonNumberHandling(JsonNumberHandling.AllowReadingFromString)]
public sealed class XolContractRequest
{
    public bool SaveDraft { get; set; } = true;
    public long Version { get; set; }
    public string? Name { get; set; }
    public int? CounterpartyId { get; set; }
    public int? CurrencyId { get; set; }
    public DateOnly? InceptionDate { get; set; }
    public DateOnly? ExpiryDate { get; set; }
    public DateOnly? ReceptionDate { get; set; }
    public string? XolType { get; set; }
    public string? LossBasis { get; set; }
    public int? TreatyYear { get; set; }
    public string? TerritoriesExcluded { get; set; }
    public string? EventDefinition { get; set; }
    public string? EventWindow { get; set; }
    public int? Hours { get; set; }
    [JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)]
    public decimal? WrittenSharePct { get; set; }
    [JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)]
    public decimal? SignedSharePct { get; set; }
    public string? ParticipationShareBasis { get; set; } = "Signed";
    public string? Memo { get; set; }
    public CoverageSelectionRequestDto? CoverageSelection { get; set; }
    public List<XolLayerRequest> Layers { get; set; } = [];
}
[JsonNumberHandling(JsonNumberHandling.AllowReadingFromString)]
public sealed class XolLayerRequest
{
    [JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] public decimal? Capacity { get; set; }
    public int Id { get; set; }
    public long Version { get; set; }
    [JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)]
    public decimal? Cover { get; set; }
    [JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)]
    public decimal? Retention { get; set; }
    [JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)]
    public decimal? AnnualTreatyCapacity { get; set; }
    [JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)]
    public decimal? Epi { get; set; }
    [JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)]
    public decimal? Mdp { get; set; }
    [JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)]
    public decimal? AdjustablePremiumRatePct { get; set; }
    public string? Loading { get; set; }
    [JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)]
    public decimal? CashLoss { get; set; }
    public int NumberOfInstallments { get; set; }
    public int NumberOfReinstatements { get; set; }
    public List<XolInstallmentDto> Installments { get; set; } = [];
    public List<XolReinstatementDto> Reinstatements { get; set; } = [];
}
public sealed record XolInstallmentDto(int Sequence, DateOnly? ExpectedSettlementDate, [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? Amount, DateOnly? SettlementDate);
public sealed record XolReinstatementDto(int Sequence, string Condition);
public sealed record XolCoverageDto(int Id, string Code, string Name, string Level);
public sealed record XolInstallmentResponse(XolInstallmentDto Details, string Status, [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? DueToUsAmount);
public sealed record XolLayerResponse(int Id, long Version, int Number, XolLayerRequest Details, [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? Capacity,
    [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? RolPct, [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? OurSharePct, [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? OurShareAmount, [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? DueToUsCover, [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? DueToUsRetention,
    [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? DueToUsEpi, [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? DueToUsMdp, [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? DueToUsCashLoss, IReadOnlyList<XolInstallmentResponse> Installments, string Status="Awaiting activation", bool CanActivate=false, IReadOnlyList<XolAdjustmentDto>? Adjustments=null);
public sealed record XolPanelDto(int Id, string Name, string? Status, [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? WrittenSharePct, [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? SignedSharePct, int IdCounterparty=0, [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? BrokeragePct=null, string? PremiumReference=null, IReadOnlyList<XolPanelLayerDto>? Layers=null);
public sealed record XolContractResponse(int ContractId, string? Umr, string Status, string? CedentName, string? CurrencyCode,
    int CurrencyDecimalPlaces, bool CanEdit, XolContractRequest Details, IReadOnlyList<XolCoverageDto> Coverages,
    IReadOnlyList<XolLayerResponse> Layers, IReadOnlyList<XolPanelDto> Panels, bool CanManagePlacement=false, bool CanManageDocuments=false, bool CanReady=false, bool CanBind=false, bool IsBackOfficer=false, bool CanApplyAdjustment=false, bool CanEditParticipation=false);

public sealed record XolVersionRequest(long Version);

public sealed record XolPanelLayerDto(int LayerId,int Number,string Status,
 [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? Mdp,
 [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? BrokerageAmount,
 [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? NetPremium,
 [property: JsonNumberHandling(JsonNumberHandling.WriteAsString)] decimal? Cover=null,
 [property: JsonNumberHandling(JsonNumberHandling.WriteAsString)] decimal? Retention=null,
 [property: JsonNumberHandling(JsonNumberHandling.WriteAsString)] decimal? Capacity=null,
 [property: JsonNumberHandling(JsonNumberHandling.WriteAsString)] decimal? Epi=null,
 [property: JsonNumberHandling(JsonNumberHandling.WriteAsString)] decimal? CashLoss=null,
 [property: JsonNumberHandling(JsonNumberHandling.WriteAsString)] decimal? AnnualTreatyCapacity=null);

public sealed record XolAdjustmentRequest(long Version,
    [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString)] decimal? AchievedPremium,
    [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString)] decimal? Epi=null,
    [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString)] decimal? AdjustableRatePct=null,
    [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString)] decimal? Mdp=null);
public sealed record XolAdjustmentDto(int Id, int LayerId,
    [property: JsonNumberHandling(JsonNumberHandling.WriteAsString)] decimal? Epi,
    [property: JsonNumberHandling(JsonNumberHandling.WriteAsString)] decimal AchievedPremium,
    [property: JsonNumberHandling(JsonNumberHandling.WriteAsString)] decimal AdjustableRatePct,
    [property: JsonNumberHandling(JsonNumberHandling.WriteAsString)] decimal Mdp, string? Loading,
    [property: JsonNumberHandling(JsonNumberHandling.WriteAsString)] decimal GrossAdjustedPremium,
    [property: JsonNumberHandling(JsonNumberHandling.WriteAsString)] decimal AdditionalPremium,
    string CurrencyCode, int CurrencyDecimalPlaces, DateTime CreatedAt);

public sealed record XolParticipationRequest(long Version,
    [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString)] decimal? WrittenSharePct,
    [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString)] decimal? SignedSharePct);
