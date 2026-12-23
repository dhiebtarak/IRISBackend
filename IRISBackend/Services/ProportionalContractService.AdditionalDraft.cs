using IRISBackend.DTOs;
using IRISBackend.Models;
using System.Text.Json;

namespace IRISBackend.Services;

public sealed partial class ProportionalContractService
{
    private static PropStatement NewAdditionalStatement(Contract contract, PropStatement source,
        PropAdditionalStatementRequest request, string user)
    {
        var old = StatementInput(source);
        var input = new PropStatementRequest
        {
            Version = contract.ContractTreatyProp.Version,
            UnderwritingYear = request.UnderwritingYear ?? old?.UnderwritingYear ?? contract.InceptionDate?.Year ?? source.PeriodStart.Year,
            StatementYear = request.StatementYear ?? source.PeriodEnd.Year,
            AdditionalToStatementId = source.Id,
            CorrectionOfStatementId = StatementRevisionService.BlockReason(contract, source) is null ? null : source.Id
        };
        if (input.CorrectionOfStatementId.HasValue)
            foreach (var code in new[] { "PremiumReserveRetained", "LossReserveRetained", "PremiumReserveReleased", "LossReserveReleased", "ProfitCommission" })
            {
                input.Entries[code] = 0;
                input.ManualOverrides.Add(code);
            }
        ValidateStatement(input);
        return new()
        {
            Status = "Draft", Number = contract.ContractTreatyProp.Statements.Max(s => s.Number) + 1,
            PeriodStart = source.PeriodStart, PeriodEnd = source.PeriodEnd,
            ExpectedStatementDate = source.ExpectedStatementDate, ExpectedSettlementDate = source.ExpectedSettlementDate,
            CalculationInputs = JsonSerializer.Serialize(input), Terms = contract.ContractTreatyProp,
            CreatedAt = DateTime.UtcNow, CreatedBy = user
        };
    }

    private static void AdditionalPreviewAllowed(Contract contract, UserProfileResponseDto user)
    {
        Require(FrontOfficerAccessRules.IsBackOfficer(user), "Only Back Officers can add a statement.", 403);
        Require(contract.Status is not ("Cancelled" or "Expired"), "This contract is not active.", 409);
    }

    public Task<ServiceResult<PropStatementDto>> PrepareAdditionalStatement(int id, int sourceStatementId, CancellationToken ct) =>
        Run(id, false, false, null, (contract, user) =>
        {
            AdditionalPreviewAllowed(contract, user);
            var pending = NewAdditionalStatement(contract, Statement(contract, sourceStatementId), new(), user.Id);
            contract.ContractTreatyProp.Statements.Add(pending);
            try
            {
                return Task.FromResult(StatementDto(contract, pending, true) with { CanDelete = false });
            }
            finally { contract.ContractTreatyProp.Statements.Remove(pending); }
        }, ct: ct);

    public Task<ServiceResult<StatementCalculationResult>> CalculateAdditionalStatement(int id, int sourceStatementId,
        PropStatementRequest request, CancellationToken ct) =>
        Run(id, false, false, null, (contract, user) =>
        {
            AdditionalPreviewAllowed(contract, user);
            ValidateStatement(request);
            var pending = NewAdditionalStatement(contract, Statement(contract, sourceStatementId),
                new() { UnderwritingYear = request.UnderwritingYear, StatementYear = request.StatementYear }, user.Id);
            var seed = StatementInput(pending)!;
            request.AdditionalToStatementId = seed.AdditionalToStatementId;
            request.CorrectionOfStatementId = seed.CorrectionOfStatementId;
            request.Revisions = [];
            return Task.FromResult(calculations.Calculate(contract, pending, request));
        }, ct: ct);

    public Task<ServiceResult<PropContractResponse>> SaveAdditionalStatement(int id, int sourceStatementId,
        PropStatementRequest request, CancellationToken ct) =>
        Update(id, true, request.Version, async (contract, user) =>
        {
            ValidateStatement(request);
            var pending = NewAdditionalStatement(contract, Statement(contract, sourceStatementId),
                new() { UnderwritingYear = request.UnderwritingYear, StatementYear = request.StatementYear }, user.Id);
            contract.ContractTreatyProp.Statements.Add(pending);
            // Assign the identity inside this transaction before creating statement-linked financial records.
            await repository.Save(ct);
            await SaveStatementCore(contract, user, pending, request, ct);
        }, ct);
}
