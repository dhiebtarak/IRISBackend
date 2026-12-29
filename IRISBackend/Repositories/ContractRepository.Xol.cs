using IRISBackend.Models;
using Microsoft.EntityFrameworkCore;
namespace IRISBackend.Repositories;

public sealed partial class ContractRepository
{
    public Task<Contract?> GetXolContractAsync(int contractId, CancellationToken cancellationToken = default) => _dbContext.Contracts
        .AsSplitQuery().Include(c => c.XolTerms).Include(c => c.IdCounterpartyNavigation).Include(c => c.IdCurrencyNavigation)
        .Include(c => c.ContractCoverageSelections).ThenInclude(s => s.IdCoverageItemNavigation)
        .Include(c => c.ContractPanels).ThenInclude(p => p.IdCounterpartyNavigation)
        .Include(c => c.ContractTreatyNonprops).ThenInclude(l => l.Installments)
        .Include(c => c.ContractTreatyNonprops).ThenInclude(l => l.Reinstatements)
        .Include(c => c.ContractTreatyNonprops).ThenInclude(l => l.Adjustments)
        .SingleOrDefaultAsync(c => c.IdContract == contractId && c.IsCurrent, cancellationToken);
}
