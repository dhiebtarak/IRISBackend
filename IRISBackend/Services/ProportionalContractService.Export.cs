namespace IRISBackend.Services;

public sealed partial class ProportionalContractService
{
    public Task<ServiceResult<PropStatementExcelFile>> ExportStatement(int id, int statementId, CancellationToken ct) =>
        Run(id, false, false, null, (contract, user) =>
            Task.FromResult(StatementExcelExporter.Create(contract, Statement(contract, statementId))), ct: ct);
}
