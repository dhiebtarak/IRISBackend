using Microsoft.EntityFrameworkCore;
namespace IRISBackend.Models;
public partial class IRISBackendContext
{
 private static void ConfigureProportional(ModelBuilder b)
 {
  b.Entity<ContractTreatyProp>(e=>{e.Property(x=>x.Version).IsConcurrencyToken();e.Property(x=>x.PcExpenseLoading).HasPrecision(19,8);e.Property(x=>x.PcLossRatioMax).HasPrecision(19,8);e.Property(x=>x.LimitOfLiability).HasPrecision(19,4);e.Property(x=>x.ShareBasis).HasMaxLength(10);e.Property(x=>x.PremiumBase).HasMaxLength(30);e.Property(x=>x.ClaimReserveBase).HasMaxLength(30);e.Property(x=>x.LossRatioBase).HasMaxLength(30);});
  b.Entity<ContractTreatyPropSurplu>(e=>{e.Property(x=>x.LimitCapacity).HasPrecision(19,4);e.Property(x=>x.CoInsurancePct).HasPrecision(19,8);});
  b.Entity<PropFrequency>(e=>{e.ToTable("PROP_FREQUENCY");e.HasKey(x=>x.PropId);e.HasOne(x=>x.Terms).WithOne(x=>x.Frequency).HasForeignKey<PropFrequency>(x=>x.PropId).OnDelete(DeleteBehavior.NoAction);});
  b.Entity<PropReserveConfig>(e=>{e.ToTable("PROP_RESERVE_CONFIG");e.HasKey(x=>new{x.PropId,x.Kind});e.Property(x=>x.Kind).HasMaxLength(10);e.HasOne(x=>x.Terms).WithMany(x=>x.Reserves).HasForeignKey(x=>x.PropId).OnDelete(DeleteBehavior.NoAction);});
  b.Entity<PropStatement>(e=>{e.ToTable("PROP_STATEMENT");e.HasKey(x=>x.Id);e.HasIndex(x=>new{x.PropId,x.Number}).IsUnique();e.HasOne(x=>x.Terms).WithMany(x=>x.Statements).HasForeignKey(x=>x.PropId).OnDelete(DeleteBehavior.NoAction);});
  b.Entity<PropStatementEntry>(e=>{e.ToTable("PROP_STATEMENT_ENTRY");e.HasKey(x=>new{x.StatementId,x.Code});e.Property(x=>x.Code).HasMaxLength(40);e.HasOne(x=>x.Statement).WithMany(x=>x.Entries).HasForeignKey(x=>x.StatementId).OnDelete(DeleteBehavior.Cascade);});
  b.Entity<PropRetainedReserve>(e=>{e.ToTable("PROP_RETAINED_RESERVE");e.HasKey(x=>x.Id);e.HasIndex(x=>new{x.StatementId,x.Kind}).IsUnique();e.Property(x=>x.Kind).HasMaxLength(10);e.HasOne(x=>x.Statement).WithMany(x=>x.Retentions).HasForeignKey(x=>x.StatementId).OnDelete(DeleteBehavior.NoAction);});
  b.Entity<PropReserveRelease>(e=>{e.ToTable("PROP_RESERVE_RELEASE");e.HasKey(x=>x.Id);e.HasOne(x=>x.Statement).WithMany(x=>x.Releases).HasForeignKey(x=>x.StatementId).OnDelete(DeleteBehavior.NoAction);e.HasOne(x=>x.Retention).WithMany(x=>x.Releases).HasForeignKey(x=>x.RetentionId).OnDelete(DeleteBehavior.NoAction);});
  b.Entity<PropDeficit>(e=>{e.ToTable("PROP_DEFICIT");e.HasKey(x=>x.Id);e.HasIndex(x=>x.OriginStatementId).IsUnique();e.HasOne(x=>x.Terms).WithMany(x=>x.Deficits).HasForeignKey(x=>x.PropId).OnDelete(DeleteBehavior.NoAction);e.HasOne(x=>x.OriginStatement).WithMany().HasForeignKey(x=>x.OriginStatementId).OnDelete(DeleteBehavior.NoAction);});
  b.Entity<PropDeficitUse>(e=>{e.ToTable("PROP_DEFICIT_USE");e.HasKey(x=>x.Id);e.HasIndex(x=>new{x.DeficitId,x.StatementId}).IsUnique();e.HasOne(x=>x.Deficit).WithMany(x=>x.Uses).HasForeignKey(x=>x.DeficitId).OnDelete(DeleteBehavior.NoAction);e.HasOne(x=>x.Statement).WithMany().HasForeignKey(x=>x.StatementId).OnDelete(DeleteBehavior.NoAction);});
  b.Entity<RemittanceRef>(e=>{e.HasOne(x=>x.ProportionalStatement).WithMany(x=>x.ReinsurerClosings).HasForeignKey(x=>x.ProportionalStatementId).OnDelete(DeleteBehavior.NoAction);e.HasIndex(x=>new{x.ProportionalStatementId,x.IdPanel}).IsUnique().HasFilter("[ProportionalStatementId] IS NOT NULL AND [is_active] = 1").HasDatabaseName("UX_PROP_CLOSING_statement_panel");e.Property(x=>x.ProportionalBrokeragePct).HasPrecision(19,8);e.Property(x=>x.ProportionalBrokerageAmount).HasPrecision(19,4);e.Property(x=>x.ProportionalOtherDeductions).HasPrecision(19,4);});
  foreach(var type in new[]{typeof(PropFrequency),typeof(PropReserveConfig),typeof(PropStatement),typeof(PropStatementEntry),typeof(PropRetainedReserve),typeof(PropReserveRelease),typeof(PropDeficit),typeof(PropDeficitUse)})
   foreach(var p in b.Entity(type).Metadata.GetProperties())
   {if(p.ClrType==typeof(decimal)||p.ClrType==typeof(decimal?)){p.SetPrecision(19);p.SetScale(p.Name.EndsWith("Pct")?8:4);} if(p.Name is "CreatedBy" or "UpdatedBy")p.SetMaxLength(450);}
 }
}
