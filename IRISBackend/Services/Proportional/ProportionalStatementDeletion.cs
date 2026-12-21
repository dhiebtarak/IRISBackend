using IRISBackend.Models;
using System.Text.Json;
using IRISBackend.DTOs;

namespace IRISBackend.Services;

public static class ProportionalStatementDeletion
{
    public static string? BlockReason(Contract contract, PropStatement statement)
    {
        if (contract.TypeOfBusiness != ContractTypeNames.TreatyProportionalSurplus)
            return "Only Surplus additional statements can be deleted.";
        if (!contract.ContractTreatyProp.Statements.Any(s => s.PeriodStart == statement.PeriodStart &&
            s.PeriodEnd == statement.PeriodEnd && s.Number < statement.Number))
            return "Original period statements cannot be deleted.";
        if (statement.Status is not ("Draft" or "NotReceived" or "Submitted"))
            return "Only draft or submitted statements before closing can be deleted.";
        if (statement.SettledDate.HasValue || statement.ReinsurerClosings.Any())
            return "Statements with a closing or settlement cannot be deleted.";
        var revisionBlock = StatementRevisionService.BlockReason(contract, statement);
        if (revisionBlock is not null) return revisionBlock;
        if (statement.Status != "Submitted" && (statement.ReceivingDate.HasValue ||
            statement.Retentions.Any() || statement.Releases.Any() ||
            contract.ContractTreatyProp.Deficits.Any(d => d.OriginStatementId == statement.Id ||
                d.Uses.Any(use => use.StatementId == statement.Id))))
            return "This draft has financial records and cannot be deleted.";
        foreach (var other in contract.ContractTreatyProp.Statements.Where(s => s.Id != statement.Id))
        {
            var input = string.IsNullOrEmpty(other.CalculationInputs) ? null :
                JsonSerializer.Deserialize<PropStatementRequest>(other.CalculationInputs);
            if (input?.CorrectionOfStatementId == statement.Id)
                return "A correction statement depends on this statement.";
            if (input?.AdditionalToStatementId == statement.Id &&
                (other.Status is not ("Draft" or "NotReceived") || other.ReceivingDate.HasValue ||
                 other.SettledDate.HasValue || other.ReinsurerClosings.Any() ||
                 other.PeriodStart != statement.PeriodStart || other.PeriodEnd != statement.PeriodEnd))
                return "A received or closed statement depends on this statement.";
        }
        return null;
    }
}
