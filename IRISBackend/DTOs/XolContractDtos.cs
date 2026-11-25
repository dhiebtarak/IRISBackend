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
    [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? DueToUsEpi, [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? DueToUsMdp, [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? DueToUsCashLoss, IReadOnlyList<XolInstallmentResponse> Installments);
public sealed record XolPanelDto(int Id, string Name, string? Status, [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? WrittenSharePct, [property: JsonNumberHandling(JsonNumberHandling.AllowReadingFromString | JsonNumberHandling.WriteAsString)] decimal? SignedSharePct);
public sealed record XolContractResponse(int ContractId, string? Umr, string Status, string? CedentName, string? CurrencyCode,
    int CurrencyDecimalPlaces, bool CanEdit, XolContractRequest Details, IReadOnlyList<XolCoverageDto> Coverages,
    IReadOnlyList<XolLayerResponse> Layers, IReadOnlyList<XolPanelDto> Panels);
