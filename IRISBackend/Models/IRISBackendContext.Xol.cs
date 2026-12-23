using Microsoft.EntityFrameworkCore;
namespace IRISBackend.Models;

public partial class IRISBackendContext
{
    private static void ConfigureXol(ModelBuilder model)
    {
        model.Entity<ContractXolTerms>(e =>
        {
            e.ToTable("CONTRACT_XOL_TERMS"); e.HasKey(x => x.IdContract);
            e.HasOne(x => x.Contract).WithOne(x => x.XolTerms).HasForeignKey<ContractXolTerms>(x => x.IdContract).OnDelete(DeleteBehavior.NoAction);
            e.Property(x => x.Version).IsConcurrencyToken();
            foreach (var name in new[] { "XolType", "LossBasis", "ParticipationShareBasis" }) e.Property<string>(name).HasMaxLength(50);
            e.Property(x => x.EventWindow).HasMaxLength(255);
            e.Property(x => x.CreatedBy).HasMaxLength(450); e.Property(x => x.UpdatedBy).HasMaxLength(450);
        });
        model.Entity<ContractTreatyNonprop>(e =>
        {
            e.Property(x => x.Retention).HasPrecision(19, 4); e.Property(x => x.AnnualTreatyCapacity).HasPrecision(19, 4);
            e.Property(x => x.CashLoss).HasPrecision(19, 4); e.Property(x => x.AdjustablePremiumRatePct).HasPrecision(19, 8);
            e.Property(x => x.IsActive).HasDefaultValue(true); e.Property(x => x.Loading).HasMaxLength(100); e.Property(x => x.Version).IsConcurrencyToken();
            e.Property(x => x.CreatedBy).HasMaxLength(450); e.Property(x => x.UpdatedBy).HasMaxLength(450);
        });
        model.Entity<XolInstallment>(e =>
        {
            e.ToTable("XOL_INSTALLMENT"); e.HasKey(x => x.Id);
            e.HasOne(x => x.Layer).WithMany(x => x.Installments).HasForeignKey(x => x.LayerId).OnDelete(DeleteBehavior.Cascade);
            e.HasIndex(x => new { x.LayerId, x.Sequence }).IsUnique().HasDatabaseName("IX_XolInstallment_LayerId_Sequence"); e.Property(x => x.Amount).HasPrecision(19, 4);
            e.Property(x => x.CreatedBy).HasMaxLength(450); e.Property(x => x.UpdatedBy).HasMaxLength(450);
        });
        model.Entity<XolReinstatement>(e =>
        {
            e.ToTable("XOL_REINSTATEMENT"); e.HasKey(x => x.Id);
            e.HasOne(x => x.Layer).WithMany(x => x.Reinstatements).HasForeignKey(x => x.LayerId).OnDelete(DeleteBehavior.Cascade);
            e.HasIndex(x => new { x.LayerId, x.Sequence }).IsUnique().HasDatabaseName("IX_XolReinstatement_LayerId_Sequence"); e.Property(x => x.Condition).HasMaxLength(50);
            e.Property(x => x.CreatedBy).HasMaxLength(450); e.Property(x => x.UpdatedBy).HasMaxLength(450);
        });
    }
}
