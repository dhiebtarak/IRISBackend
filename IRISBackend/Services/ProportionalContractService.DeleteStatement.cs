using IRISBackend.DTOs;
using System.Text.Json;

namespace IRISBackend.Services;

public sealed partial class ProportionalContractService
{
    public Task<ServiceResult<PropContractResponse>> DeleteStatement(int id, int statementId,
        PropVersionRequest request, CancellationToken ct) =>
        Update(id, true, request.Version, async (contract, user) =>
        {
            var statement = Statement(contract, statementId);
            var reason = ProportionalStatementDeletion.BlockReason(contract, statement);
            Require(reason is null, reason ?? "Statement cannot be deleted.", 409);
            var now = DateTime.UtcNow;
            var original = contract.ContractTreatyProp.Statements
                .Where(s => s.PeriodStart == statement.PeriodStart && s.PeriodEnd == statement.PeriodEnd)
                .OrderBy(s => s.Number).First();
            // Remaining drafts keep their entries and identity; only their source link moves to the period original.
            foreach (var other in contract.ContractTreatyProp.Statements.Where(s => s.Id != statement.Id))
            {
                var input = StatementInput(other);
                if (input?.AdditionalToStatementId != statement.Id) continue;
                input.AdditionalToStatementId = original.Id;
                other.CalculationInputs = JsonSerializer.Serialize(input);
                other.UpdatedAt = now;
                other.UpdatedBy = user.Id;
            }
            if (statement.Status == "Submitted")
            {
                var rewind = new StatementRevisionService.Rewind(contract, statement);
                foreach (var retention in rewind.Releases.Select(r => r.Retention).Distinct())
                {
                    retention.UpdatedAt = now;
                    retention.UpdatedBy = user.Id;
                }
                foreach (var deficit in rewind.Uses.Select(u => u.Deficit).Distinct())
                {
                    deficit.UpdatedAt = now;
                    deficit.UpdatedBy = user.Id;
                }
                await repository.RemoveStatementEffects(rewind, ct);
                repository.RemoveStatementDeficits(rewind.Deficits);
                foreach (var deficit in rewind.Deficits) contract.ContractTreatyProp.Deficits.Remove(deficit);
            }
            await repository.RemoveStatementRecord(statement, ct);
            contract.ContractTreatyProp.Statements.Remove(statement);
        }, ct);
}
