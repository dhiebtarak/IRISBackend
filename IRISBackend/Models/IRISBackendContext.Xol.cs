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
            e.HasOne<ContractTreatyNonprop>().WithMany().HasForeignKey(x=>x.ActiveLayerId).OnDelete(DeleteBehavior.NoAction);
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
        model.Entity<XolLayerActivation>(e=>{
            e.ToTable("XOL_LAYER_ACTIVATION");e.HasKey(x=>x.Id);
            e.HasOne<ContractXolTerms>().WithMany().HasForeignKey(x=>x.IdContract).OnDelete(DeleteBehavior.NoAction);
            e.HasOne<ContractTreatyNonprop>().WithMany().HasForeignKey(x=>x.LayerId).OnDelete(DeleteBehavior.NoAction);
            e.HasOne<ContractTreatyNonprop>().WithMany().HasForeignKey(x=>x.PreviousLayerId).OnDelete(DeleteBehavior.NoAction);
            e.HasIndex(x=>new{x.IdContract,x.LayerId}).IsUnique();e.Property(x=>x.ActivatedBy).HasMaxLength(450);
        });
        model.Entity<XolLayerAdjustment>(e =>
        {
            e.ToTable("XOL_LAYER_ADJUSTMENT", t =>
            {
                t.HasCheckConstraint("CK_XOL_ADJUSTMENT_AMOUNTS", "([Epi] IS NULL OR [Epi]>=0) AND [AchievedPremium]>=0 AND [Mdp]>=0 AND [GrossAdjustedPremium]>=0 AND [AdditionalPremium]>=0");
                t.HasCheckConstraint("CK_XOL_ADJUSTMENT_RATE", "[AdjustableRatePct] BETWEEN 0 AND 100");
                t.HasCheckConstraint("CK_XOL_ADJUSTMENT_PRECISION", "[CurrencyDecimalPlaces] BETWEEN 0 AND 4");
            });
            e.HasKey(x => x.Id);
            e.HasOne(x => x.Layer).WithMany(x => x.Adjustments).HasForeignKey(x => x.LayerId).OnDelete(DeleteBehavior.NoAction);
            e.HasIndex(x => new { x.LayerId, x.ContractVersion }).IsUnique().HasDatabaseName("UX_XOL_ADJUSTMENT_LAYER_VERSION");
            foreach (var name in new[] { "Epi", "AchievedPremium", "Mdp", "GrossAdjustedPremium", "AdditionalPremium" })
                e.Property(name).HasPrecision(19, 4);
            e.Property(x => x.AdjustableRatePct).HasPrecision(19, 8);
            e.Property(x => x.Loading).HasMaxLength(100);
            e.Property(x => x.CurrencyCode).HasMaxLength(20);
            e.Property(x => x.CreatedBy).HasMaxLength(450);
        });
        model.Entity<XolInstallment>(e =>
        {
            e.ToTable("XOL_INSTALLMENT",t=>t.HasCheckConstraint("CK_XOL_REMINDER_INTERVAL","[ReminderIntervalDays] BETWEEN 1 AND 365")); e.HasKey(x => x.Id);
            e.Property(x=>x.ReminderIntervalDays).HasDefaultValue(15);
            e.HasIndex(x=>new{x.SettlementDate,x.LastReminderAt}).HasDatabaseName("IX_XOL_INSTALLMENT_REMINDERS");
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
