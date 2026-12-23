namespace IRISBackend.Models;

public partial class Contract { public ContractXolTerms? XolTerms { get; set; } }
public sealed class ContractXolTerms
{
    public int IdContract { get; set; }
    public string? XolType { get; set; }
    public string? LossBasis { get; set; }
    public int? TreatyYear { get; set; }
    public string? TerritoriesExcluded { get; set; }
    public string? EventDefinition { get; set; }
    public string? EventWindow { get; set; }
    public int? Hours { get; set; }
    // Legacy rows may have an unset basis; the XOL service always uses signed share.
    public string? ParticipationShareBasis { get; set; }
    public long Version { get; set; }
    public DateTime CreatedAt { get; set; }
    public string CreatedBy { get; set; } = "";
    public DateTime? UpdatedAt { get; set; }
    public string? UpdatedBy { get; set; }
    public Contract Contract { get; set; } = null!;
}
public partial class ContractTreatyNonprop
{
    public decimal? Retention { get; set; }
    public decimal? AnnualTreatyCapacity { get; set; }
    public string? Loading { get; set; }
    public decimal? CashLoss { get; set; }
    public bool IsActive { get; set; } = true;
    public long Version { get; set; }
    public DateTime? CreatedAt { get; set; }
    public string? CreatedBy { get; set; }
    public DateTime? UpdatedAt { get; set; }
    public string? UpdatedBy { get; set; }
    public ICollection<XolInstallment> Installments { get; set; } = new List<XolInstallment>();
    public ICollection<XolReinstatement> Reinstatements { get; set; } = new List<XolReinstatement>();
}
public sealed class XolInstallment
{
    public int Id { get; set; }
    public int LayerId { get; set; }
    public int Sequence { get; set; }
    public DateOnly? ExpectedSettlementDate { get; set; }
    public decimal? Amount { get; set; }
    public DateOnly? SettlementDate { get; set; }
    public DateTime CreatedAt { get; set; }
    public string CreatedBy { get; set; } = "";
    public DateTime? UpdatedAt { get; set; }
    public string? UpdatedBy { get; set; }
    public ContractTreatyNonprop Layer { get; set; } = null!;
}
public sealed class XolReinstatement
{
    public int Id { get; set; }
    public int LayerId { get; set; }
    public int Sequence { get; set; }
    public string Condition { get; set; } = "";
    public DateTime CreatedAt { get; set; }
    public string CreatedBy { get; set; } = "";
    public DateTime? UpdatedAt { get; set; }
    public string? UpdatedBy { get; set; }
    public ContractTreatyNonprop Layer { get; set; } = null!;
}
