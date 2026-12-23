using System.Security.Claims;
using AutoMapper;
using IRISBackend.DTOs;
using IRISBackend.Models;
using IRISBackend.Repositories;
using IRISBackend.Services;
using IRISBackend.Validators;
using Microsoft.AspNetCore.Http;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;
namespace IRISBackend.Tests;

public sealed partial class OutgoingRemittanceIntegrationTests
{
    private sealed class XolUser(string position, string id) : IUserService
    {
        public Task<ServiceResult<UserProfileResponseDto>> GetCurrentUserAsync(ClaimsPrincipal principal) => Task.FromResult(ServiceResult<UserProfileResponseDto>.Success(new() { Id = id, Department = "Reassurance", Position = position, Roles = [IdentityRoles.Employee] }));
    }
    private XolContractService Xol(string position = "Front Officer", string id = "back-user")
    {
        var repository = new ContractRepository(_db, NullLogger<ContractRepository>.Instance);
        var map = new MapperConfiguration(cfg => cfg.AddProfile<IRISBackend.Mappings.XolMappingProfile>(), NullLoggerFactory.Instance).CreateMapper();
        return new(repository, new ReferenceDataRepository(_db), new CoverageSelectionService(new CoverageRepository(_db)), new ContractUmrGenerator(repository), new XolUser(position, id), new RequestAccessor { HttpContext = new DefaultHttpContext { User = new ClaimsPrincipal(new ClaimsIdentity([new System.Security.Claims.Claim(ClaimTypes.NameIdentifier, id)], "test")) } }, new XolContractRequestValidator(), map);
    }
    private async Task<XolContractRequest> XolRequest()
    {
        var cover = await _db.CoverageItems.SingleOrDefaultAsync(c => c.CoverageCode == "TEST");
        cover ??= new CoverageItem { CoverageCode = "TEST", CoverageName = "Test coverage", CoverageLevel = "MAIN_COVER", CreatedBy = "back-user", CreatedAt = DateTime.UtcNow, IsActive = true }; if(cover.IdCoverageItem==0) _db.CoverageItems.Add(cover); await _db.SaveChangesAsync();
        return new() { SaveDraft = false, Name = "XOL fixture", CounterpartyId = _receipt.IdCounterparty, CurrencyId = _receipt.IdCurrency, InceptionDate = new(2026, 1, 1), ExpiryDate = new(2026, 12, 31), LossBasis = "Test basis", TreatyYear = 2026, WrittenSharePct = 3, SignedSharePct = 2, CoverageSelection = new() { PrimaryMainCoverId = cover.IdCoverageItem, CoverageIds = [cover.IdCoverageItem] }, Layers = [new() { Cover = 4000000, Retention = 1000000, Epi = 2000000, Mdp = 96000, AdjustablePremiumRatePct = 5.26m, NumberOfInstallments = 1, Installments = [new(1, new(2026, 3, 1), 32000, null)], NumberOfReinstatements = 1, Reinstatements = [new(1, "Free")] }] };
    }
    [Fact]
    public async Task XolCreatesDraftAndLayersWithBackendCalculationsAndSharedReferences()
    {
        var service = Xol(); var draft = await service.SaveAsync(null, new(), default); Assert.True(draft.Succeeded, draft.Error?.Message); Assert.Null(draft.Value!.Umr); Assert.Equal("Draft", draft.Value.Status);
        var request = await XolRequest(); var created = await service.SaveAsync(null, request, default); Assert.True(created.Succeeded, created.Error?.Message + string.Join(";", created.Error?.Errors ?? []));
        var result = created.Value!; Assert.Null(result.Details.XolType); Assert.StartsWith("IT26-X-TEST-", result.Umr); Assert.Equal("Draft", result.Status); var layer = Assert.Single(result.Layers);
        Assert.Equal(5000000m, layer.Capacity); Assert.Equal(2.63m, layer.RolPct); Assert.Equal("Signed", result.Details.ParticipationShareBasis); Assert.Equal(100000m, layer.OurShareAmount); Assert.Equal(80000m, layer.DueToUsCover); Assert.Equal(20000m, layer.DueToUsRetention); Assert.Equal(640m, layer.Installments[0].DueToUsAmount); Assert.Single(layer.Installments);
        request = result.Details; request.ParticipationShareBasis = "Written"; var updated = await service.SaveAsync(result.ContractId, request, default); Assert.True(updated.Succeeded, updated.Error?.Message); Assert.Equal("Signed", updated.Value!.Details.ParticipationShareBasis); Assert.Equal(100000m, updated.Value.Layers[0].OurShareAmount);
        var stale = await service.SaveAsync(result.ContractId, request, default); Assert.Equal(409, stale.StatusCode);
        var layerInput = updated.Value.Layers[0].Details; layerInput.Retention = 2000000m; var edited = await service.ChangeLayerAsync(result.ContractId, layer.Id, layerInput, false, default); Assert.True(edited.Succeeded, edited.Error?.Message); Assert.Equal(6000000m, edited.Value!.Layers[0].Capacity);
        var added = await service.ChangeLayerAsync(result.ContractId, null, new() { Cover = 100, Retention = 0 }, false, default); Assert.True(added.Succeeded, added.Error?.Message); Assert.Equal(2, added.Value!.Layers.Count);
        var removed = await service.ChangeLayerAsync(result.ContractId, added.Value.Layers[1].Id, added.Value.Layers[1].Details, true, default); Assert.True(removed.Succeeded, removed.Error?.Message); Assert.Single(removed.Value!.Layers);
        Assert.Equal(1, await _db.ContractUmrSequences.CountAsync()); Assert.Single(await _db.Contracts.Where(c => c.TypeOfBusiness == "Facultative").ToListAsync());
    }
    [Fact]
    public async Task XolUsesSignedShareForLegacyRowsAndNeverFallsBackToWrittenShare()
    {
        var service = Xol();
        var request = await XolRequest(); request.WrittenSharePct = 15m; request.SignedSharePct = 10m;
        var created = await service.SaveAsync(null, request, default); Assert.True(created.Succeeded, created.Error?.Message);
        var entity = await _db.Contracts.Include(c => c.XolTerms).SingleAsync(c => c.IdContract == created.Value!.ContractId);
        entity.XolTerms!.ParticipationShareBasis = null; await _db.SaveChangesAsync();
        var existing = await service.GetAsync(entity.IdContract, default);
        Assert.Equal("Signed", existing.Value!.Details.ParticipationShareBasis);
        Assert.Equal(500000m, existing.Value.Layers[0].OurShareAmount);
        Assert.Equal(3200m, existing.Value.Layers[0].Installments[0].DueToUsAmount);
        entity.SignedSharePctCedent = 0m; await _db.SaveChangesAsync();
        var zero = await service.GetAsync(entity.IdContract, default); Assert.Equal(0m, zero.Value!.Layers[0].OurShareAmount);
        entity.SignedSharePctCedent = null; await _db.SaveChangesAsync();
        var missing = await service.GetAsync(entity.IdContract, default); Assert.Null(missing.Value!.Layers[0].OurShareAmount);
    }
    [Fact]
    public async Task XolEnforcesRoleOwnershipTypeAndLayerScope()
    {
        var service = Xol(); var result = await service.SaveAsync(null, await XolRequest(), default); Assert.True(result.Succeeded, result.Error?.Message); var first = result.Value!;
        Assert.Equal(403, (await Xol("Back Officer").SaveAsync(first.ContractId, first.Details, default)).StatusCode);
        Assert.True((await Xol("Back Officer", "finance-user").GetAsync(first.ContractId, default)).Succeeded);
        Assert.Equal(403, (await Xol("Front Officer", "finance-user").GetAsync(first.ContractId, default)).StatusCode);
        Assert.Equal(403, (await Xol("Finance Officer").GetAsync(first.ContractId, default)).StatusCode);
        Assert.Equal(404, (await service.GetAsync(-1, default)).StatusCode);
        var fac = await _db.Contracts.FindAsync(_invoice.IdContract); fac!.IsCurrent = true; await _db.SaveChangesAsync(); Assert.Equal(409, (await service.GetAsync(_invoice.IdContract, default)).StatusCode);
        var second = await service.SaveAsync(null, await XolRequest(), default); Assert.True(second.Succeeded, second.Error?.Message);
        Assert.Equal(404, (await service.ChangeLayerAsync(first.ContractId, second.Value!.Layers[0].Id, second.Value.Layers[0].Details, false, default)).StatusCode);
        first.Details.Layers[0].Cover = -1; Assert.Equal(400, (await service.SaveAsync(first.ContractId, first.Details, default)).StatusCode);
    }
    [Fact]
    public async Task XolDeploymentIsRepeatableAndPreservesExistingFinancialData()
    {
        var root = new DirectoryInfo(AppContext.BaseDirectory); while (root is not null && !Directory.Exists(Path.Combine(root.FullName, "IRISBackend", "Deployment"))) root = root.Parent;
        var sql = await File.ReadAllTextAsync(Path.Combine(root!.FullName, "IRISBackend", "Deployment", "20261124_xol_phase1.sql"));
        // Exercise the legacy integer rate upgrade without touching a business database.
        await _db.Database.ExecuteSqlRawAsync("ALTER TABLE dbo.CONTRACT_TREATY_NONPROP ALTER COLUMN Adjustable_premium_rate_pct int NULL;");
        var before = await _db.Invoices.Select(i => new { i.IdInvoice, i.GrossPremium, i.InvoiceNumber }).ToListAsync();
        await _db.Database.ExecuteSqlRawAsync(sql); await _db.Database.ExecuteSqlRawAsync(sql);
        var after = await _db.Invoices.Select(i => new { i.IdInvoice, i.GrossPremium, i.InvoiceNumber }).ToListAsync(); Assert.Equal(before, after);
    }
}
