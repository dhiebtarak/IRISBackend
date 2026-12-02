using IRISBackend.Models;
using Microsoft.EntityFrameworkCore;
namespace IRISBackend.Repositories;
public sealed class ProportionalRepository(IRISBackendContext db)
{
 public IQueryable<Contract> Contracts=>db.Contracts.AsSplitQuery().Include(c=>c.ContractTreatyProp).ThenInclude(t=>t.ContractTreatyPropQuotaShare)
 .Include(c=>c.ContractTreatyProp).ThenInclude(t=>t.ContractTreatyPropSurplu).Include(c=>c.ContractTreatyProp).ThenInclude(t=>t.Frequency)
 .Include(c=>c.ContractTreatyProp).ThenInclude(t=>t.Reserves).Include(c=>c.ContractTreatyProp).ThenInclude(t=>t.Deficits).ThenInclude(d=>d.Uses)
 .Include(c=>c.ContractTreatyProp).ThenInclude(t=>t.Statements).ThenInclude(s=>s.Entries)
 .Include(c=>c.ContractTreatyProp).ThenInclude(t=>t.Statements).ThenInclude(s=>s.Retentions).ThenInclude(r=>r.Releases)
 .Include(c=>c.ContractTreatyProp).ThenInclude(t=>t.Statements).ThenInclude(s=>s.ReinsurerClosings)
 .Include(c=>c.ContractPanels).ThenInclude(p=>p.IdCounterpartyNavigation).Include(c=>c.IdCurrencyNavigation).Include(c=>c.IdCounterpartyNavigation)
 .Include(c=>c.ContractCoverageSelections).ThenInclude(s=>s.IdCoverageItemNavigation);
 public Task<Contract?> Get(int id,CancellationToken ct)=>Contracts.SingleOrDefaultAsync(c=>c.IdContract==id&&c.IsCurrent,ct);
 public void RemoveStatements(IEnumerable<PropStatement> rows)=>db.RemoveRange(rows);
 public Task<bool> IsReinsurer(int id,CancellationToken ct)=>db.Counterparties.AnyAsync(c=>c.Id==id&&c.IsActive&&c.TypeAssignments.Any(t=>t.Type=="Reinsurer"),ct);
 public Task<int> Save(CancellationToken ct)=>db.SaveChangesAsync(ct);
 public async Task NotifyBackOfficers(Contract c,PropStatement s,string user,CancellationToken ct)
 {var recipients=await db.AspNetUsers.Where(u=>u.Position!=null&&u.Position.Trim().ToLower()=="back officer").Select(u=>u.Id).ToArrayAsync(ct);foreach(var id in recipients)db.Notifications.Add(new(){RecipientUserId=id,RecipientRole="Back Officer",NotificationType="ProportionalClosingReminder",Title="Treaty closing follow-up",Message=$"{c.Umr??c.Name}: statement {s.Number} is awaiting its cedent closing.",EntityType="PROP_STATEMENT",EntityId=s.Id,TargetRoute=$"/workspace/reassurance/back-officer/contracts/proportional/{c.IdContract}",CreatedAt=DateTime.UtcNow,CreatedBy=user});}
}
