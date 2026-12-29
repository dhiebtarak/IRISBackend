using AutoMapper;
using FluentValidation;
using IRISBackend.DTOs;
using IRISBackend.Models;
using IRISBackend.Repositories;
using Microsoft.EntityFrameworkCore;
using Microsoft.Data.SqlClient;
namespace IRISBackend.Services;

public sealed partial class XolContractService(IContractRepository repository, IReferenceDataRepository references,
    ICoverageSelectionService coverage, IContractUmrGenerator umr, IUserService users, IHttpContextAccessor http,
    IValidator<XolContractRequest> validator, IMapper mapper, IConfiguration? configuration = null, IRISBackendContext? db = null) : IXolContractService
{
    private static ServiceResult<T> Fail<T>(string message, int status = 400, IEnumerable<string>? errors = null) => ServiceResult<T>.Failure(message, errors, status);
    private async Task<ServiceResult<UserProfileResponseDto>> Reader(bool edit)
    {
        if (http.HttpContext?.User.Identity?.IsAuthenticated != true) return Fail<UserProfileResponseDto>("Authentication required.", 401);
        var result = await users.GetCurrentUserAsync(http.HttpContext.User);
        if (!result.Succeeded) return result;
        if (!result.Value!.IsEnabled || !(edit ? FrontOfficerAccessRules.IsFrontOfficer(result.Value) : FrontOfficerAccessRules.IsFrontOrBackOfficer(result.Value)))
            return Fail<UserProfileResponseDto>("This operation is not permitted.", 403);
        return result;
    }
    private static int Access(Contract c, UserProfileResponseDto user, bool edit)
    {
        if (c.TypeOfBusiness != "XOL" || c.XolTerms is null) return 409;
        if (edit && (c.IdUser != user.Id || !FrontOfficerAccessRules.IsFrontOfficer(user))) return 403;
        if (!edit && c.IdUser != user.Id && !FrontOfficerAccessRules.IsBackOfficer(user)) return 403;
        if (edit && ContractConstants.NormalizeStatus(c.Status) != ContractConstants.DraftStatus) return 409;
        return 200;
    }
    public async Task<ServiceResult<XolContractResponse>> GetAsync(int id, CancellationToken ct)
    {
        var user = await Reader(false); if (!user.Succeeded) return Fail<XolContractResponse>(user.Error!.Message, user.StatusCode);
        var c = await repository.GetXolContractAsync(id, ct); if (c is null) return Fail<XolContractResponse>("Contract not found.", 404);
        var status = Access(c, user.Value!, false); if (status != 200) return Fail<XolContractResponse>("Contract access or type is invalid.", status);
        return ServiceResult<XolContractResponse>.Success(Response(c, user.Value!));
    }
    public async Task<ServiceResult<XolContractResponse>> SaveAsync(int? id, XolContractRequest request, CancellationToken ct)
    {
        var user = await Reader(true); if (!user.Succeeded) return Fail<XolContractResponse>(user.Error!.Message, user.StatusCode);
        foreach (var (path, value) in new[] { ("Xol:LossBases", request.LossBasis) })
        {
            var choices = configuration?.GetSection(path).Get<string[]>() ?? [];
            if (!string.IsNullOrWhiteSpace(value) && choices.Length > 0 && !choices.Contains(value.Trim(), StringComparer.OrdinalIgnoreCase))
                return Fail<XolContractResponse>("Select a configured " + (path == "Xol:Types" ? "XOL type." : "loss basis."));
        }
        var currency = request.CurrencyId.HasValue ? await references.GetActiveCurrencyByIdAsync(request.CurrencyId.Value, ct) : null;
        if (request.Layers is null) return Fail<XolContractResponse>("Layers are required.");
        try { foreach (var layer in request.Layers) if (layer is not null) XolLayerNormalizer.Normalize(layer, currency?.DecimalPlaces ?? 2); }
        catch (ArgumentException e) { return Fail<XolContractResponse>(e.Message); }
        var valid = await validator.ValidateAsync(request, ct);
        if (!valid.IsValid) return Fail<XolContractResponse>("Contract validation failed.", 400, valid.Errors.Select(x => x.PropertyName + ": " + x.ErrorMessage));
        if (request.CounterpartyId.HasValue && await references.GetActiveCedentByIdAsync(request.CounterpartyId.Value, ct) is null) return Fail<XolContractResponse>("CounterpartyId: Select an active cedent.");
        if (request.CurrencyId.HasValue && currency is null) return Fail<XolContractResponse>("CurrencyId: Select an active currency.");
        CoverageSelectionPlan? plan = null;
        if (request.CoverageSelection is not null)
        {
            var selection = await coverage.ValidateTreatyAsync(request.CoverageSelection, ct);
            if (!selection.Succeeded) return Fail<XolContractResponse>(selection.Error!.Message, selection.StatusCode, selection.Error.Errors);
            plan = selection.Value;
        }
        var dateErrors = request.Layers.SelectMany(l => l.Installments).Where(i =>
            (i.ExpectedSettlementDate.HasValue && (request.InceptionDate.HasValue && i.ExpectedSettlementDate < request.InceptionDate || request.ExpiryDate.HasValue && i.ExpectedSettlementDate > request.ExpiryDate)) ||
            (i.SettlementDate.HasValue && (request.InceptionDate.HasValue && i.SettlementDate < request.InceptionDate || request.ExpiryDate.HasValue && i.SettlementDate > request.ExpiryDate))).Any();
        if (dateErrors) return Fail<XolContractResponse>("Installment dates must fall within the contract period.");
        if (request.Layers.Where(l => l.Id > 0).Select(l => l.Id).Distinct().Count() != request.Layers.Count(l => l.Id > 0)) return Fail<XolContractResponse>("Duplicate layer IDs.");
        await using var tx = await repository.BeginTransactionAsync(ct);
        try
        {
            var c = id.HasValue ? await repository.GetXolContractAsync(id.Value, ct) : new Contract { TypeOfBusiness = "XOL", Status = "Draft", IdUser = user.Value!.Id, CreatedBy = user.Value.Id, CreatedAt = DateTime.UtcNow, CreationDate = DateOnly.FromDateTime(DateTime.UtcNow), IsCurrent = true };
            if (c is null) return Fail<XolContractResponse>("Contract not found.", 404);
            if (id.HasValue)
            {
                var access = Access(c, user.Value!, true); if (access != 200) return Fail<XolContractResponse>("Only the owning Front Officer can edit a Draft XOL contract.", access);
                if (c.XolTerms!.Version != request.Version) return Fail<XolContractResponse>("The contract changed. Reload before saving.", 409);
            }
            else if (request.Layers.Any(l => l.Id != 0)) return Fail<XolContractResponse>("New contracts cannot reference existing layers.");
            if (request.Layers.Any(l => l.Id > 0 && !c.ContractTreatyNonprops.Any(e => e.IdContractNonprop == l.Id && e.IsActive))) return Fail<XolContractResponse>("Layer not found on this contract.", 404);
            if (request.Layers.Any(l => l.Id > 0 && c.ContractTreatyNonprops.Single(e => e.IdContractNonprop == l.Id).Version != l.Version)) return Fail<XolContractResponse>("A layer changed. Reload before saving.", 409);
            // Existing persisted ordering is authoritative; newly appended layers retain request order.
            request.Layers=request.Layers.OrderBy(input=>input.Id>0?c.ContractTreatyNonprops.Single(l=>l.IdContractNonprop==input.Id).LayerNumber??0:int.MaxValue).ToList();
            try
            {
                for(var index=1;index<request.Layers.Count;index++)
                {
                    var previous=request.Layers[index-1];var input=request.Layers[index];
                    input.Retention=XolCalculations.Capacity(previous.Cover,previous.Retention);
                    XolLayerNormalizer.Normalize(input,currency?.DecimalPlaces??2);
                    var existing=input.Id>0?c.ContractTreatyNonprops.Single(l=>l.IdContractNonprop==input.Id):null;
                    if(existing is not null&&existing.Installments.Any(row=>row.SettlementDate.HasValue)&&existing.Retention!=input.Retention)
                        return Fail<XolContractResponse>("A layer sequence affecting settled installments cannot be changed.",409);
                }
            }
            catch(ArgumentException error){return Fail<XolContractResponse>(error.Message);}
            var chained=await validator.ValidateAsync(request,ct);
            if(!chained.IsValid)return Fail<XolContractResponse>("Layer sequence validation failed.",400,chained.Errors.Select(error=>error.ErrorMessage));
            var now = DateTime.UtcNow; var userId = user.Value!.Id;
            c.Name = request.Name?.Trim(); c.IdCounterparty = request.CounterpartyId; c.IdCurrency = request.CurrencyId;
            c.InceptionDate = request.InceptionDate; c.ExpiryDate = request.ExpiryDate; c.ReceptionDate = request.ReceptionDate;
            c.WrittenSharePctCedent = request.WrittenSharePct; c.SignedSharePctCedent = request.SignedSharePct; c.MemoText = request.Memo;
            c.UpdatedAt = now; c.UpdatedBy = userId;
            c.XolTerms ??= new() { CreatedAt = now, CreatedBy = userId };
            var t = c.XolTerms; t.XolType = request.XolType?.Trim(); t.LossBasis = request.LossBasis?.Trim(); t.TreatyYear = request.TreatyYear;
            t.TerritoriesExcluded = request.TerritoriesExcluded; t.EventDefinition = request.EventDefinition; t.EventWindow = request.EventWindow;
            t.Hours = request.Hours; t.ParticipationShareBasis = "Signed"; t.Version++; t.UpdatedAt = now; t.UpdatedBy = userId;
            if (!request.SaveDraft && string.IsNullOrEmpty(c.Umr))
            {
                if (plan is null) return Fail<XolContractResponse>("CoverageSelection: Select at least one main cover.");
                var number = await umr.GenerateAsync("XOL", request.InceptionDate!.Value, plan, ct);
                if (!number.Succeeded) return Fail<XolContractResponse>(number.Error!.Message, number.StatusCode);
                c.Umr = number.Value;
            }
            foreach (var removed in c.ContractTreatyNonprops.Where(l => l.IsActive && !request.Layers.Any(r => r.Id == l.IdContractNonprop)))
            {
                if (removed.Installments.Any(i => i.SettlementDate.HasValue)) return Fail<XolContractResponse>("A layer with settled installments cannot be removed.", 409);
                removed.IsActive = false; removed.Version++; removed.UpdatedAt = now; removed.UpdatedBy = userId;
            }
            var nextNumber = c.ContractTreatyNonprops.Select(l => l.LayerNumber ?? 0).DefaultIfEmpty().Max();
            foreach (var input in request.Layers)
            {
                var layer = input.Id > 0 ? c.ContractTreatyNonprops.Single(l => l.IdContractNonprop == input.Id) : new ContractTreatyNonprop { LayerNumber = ++nextNumber, CreatedAt = now, CreatedBy = userId };
                if (input.Id == 0) c.ContractTreatyNonprops.Add(layer);
                layer.LayerLimit = input.Cover; layer.Retention = input.Retention; layer.Capacity = XolCalculations.Capacity(input.Cover, input.Retention);
                layer.AnnualTreatyCapacity = input.AnnualTreatyCapacity; layer.Epi = input.Epi; layer.Mdp = input.Mdp;
                layer.AdjustablePremiumRatePct = input.AdjustablePremiumRatePct; layer.RateOnLinePct = XolCalculations.Rol(input.AdjustablePremiumRatePct, input.Epi, input.Cover);
                layer.Loading = input.Loading; layer.CashLoss = input.CashLoss; layer.NbOfInstallments = input.NumberOfInstallments; layer.ReinstatementCounter = input.NumberOfReinstatements;
                layer.Version++; layer.UpdatedAt = now; layer.UpdatedBy = userId;
                foreach (var old in layer.Installments.Where(i => !input.Installments.Any(n => n.Sequence == i.Sequence)).ToArray())
                { if (old.SettlementDate.HasValue) return Fail<XolContractResponse>("Settled installment rows cannot be removed.", 409); layer.Installments.Remove(old); }
                foreach (var row in input.Installments)
                {
                    var item = layer.Installments.SingleOrDefault(i => i.Sequence == row.Sequence);
                    if (item is null) { item = new() { Sequence = row.Sequence, CreatedAt = now, CreatedBy = userId }; layer.Installments.Add(item); }
                    item.ExpectedSettlementDate = row.ExpectedSettlementDate; item.Amount = row.Amount; item.SettlementDate = row.SettlementDate; item.UpdatedAt = now; item.UpdatedBy = userId;
                }
                foreach (var old in layer.Reinstatements.Where(i => !input.Reinstatements.Any(n => n.Sequence == i.Sequence)).ToArray()) layer.Reinstatements.Remove(old);
                foreach (var row in input.Reinstatements)
                {
                    var item = layer.Reinstatements.SingleOrDefault(i => i.Sequence == row.Sequence);
                    if (item is null) { item = new() { Sequence = row.Sequence, CreatedAt = now, CreatedBy = userId }; layer.Reinstatements.Add(item); }
                    item.Condition = row.Condition; item.UpdatedAt = now; item.UpdatedBy = userId;
                }
            }
            if (!id.HasValue) await repository.AddAsync(c, ct);
            await repository.SaveChangesAsync(ct);
            if (plan is not null) await coverage.ReplaceSelectionsAsync(c.IdContract, plan, userId, now, ct);
            else if (id.HasValue) await coverage.ReplaceSelectionsAsync(c.IdContract, new CoverageSelectionPlan(), userId, now, ct);
            await tx.CommitAsync(ct);
            // Query after commit to obtain actual reference names and child IDs; no client-derived financial values.
            var result = await GetAsync(c.IdContract, ct);
            return result.Succeeded ? ServiceResult<XolContractResponse>.Success(result.Value!, id.HasValue ? 200 : 201) : result;
        }
        catch (DbUpdateConcurrencyException) { return Fail<XolContractResponse>("Concurrent update. Reload before saving.", 409); }
        catch (DbUpdateException e) when (e.InnerException is SqlException { Number: 2601 or 2627 }) { return Fail<XolContractResponse>("Conflicting layer or UMR. Reload and retry.", 409); }
        catch (SqlException e) when (e.Number == 1205) { return Fail<XolContractResponse>("Concurrent update. Reload and retry.", 409); }
    }
    public async Task<ServiceResult<XolContractResponse>> ChangeLayerAsync(int contractId, int? layerId, XolLayerRequest? input, bool remove, CancellationToken ct)
    {
        var existing = await GetAsync(contractId, ct); if (!existing.Succeeded) return existing;
        var request = existing.Value!.Details;
        if (layerId.HasValue)
        {
            var old = request.Layers.SingleOrDefault(l => l.Id == layerId); if (old is null) return Fail<XolContractResponse>("Layer not found on this contract.", 404);
            if (input is not null && input.Id != layerId.Value) return Fail<XolContractResponse>("Route and body layer IDs must match.");
            if (remove && input is not null && input.Version != old.Version) return Fail<XolContractResponse>("Layer changed. Reload before deleting.", 409);
            request.Layers.Remove(old);
        }
        else if (input?.Id != 0) return Fail<XolContractResponse>("New layer ID must be zero.");
        if (!remove && input is not null) request.Layers.Add(input);
        return await SaveAsync(contractId, request, ct);
    }
    private XolContractResponse Response(Contract c, UserProfileResponseDto user)
    {
        var t = c.XolTerms!; var precision = Math.Clamp(c.IdCurrencyNavigation?.DecimalPlaces ?? 2, 0, 4);
        // Signed share is the confirmed XOL basis, including legacy rows whose basis was unset.
        decimal? share = c.SignedSharePctCedent;
        decimal? Due(decimal? amount) => XolCalculations.Share(amount, share, precision);
        var layers = c.ContractTreatyNonprops.Where(l => l.IsActive).OrderBy(l => l.LayerNumber).Select(l =>
        {
            var detail = new XolLayerRequest
            {
                Id = l.IdContractNonprop,
                Version = l.Version,
                Cover = l.LayerLimit,
                Retention = l.Retention,
                Capacity = l.Capacity,
                AnnualTreatyCapacity = l.AnnualTreatyCapacity,
                Epi = l.Epi,
                Mdp = l.Mdp,
                AdjustablePremiumRatePct = l.AdjustablePremiumRatePct,
                Loading = l.Loading,
                CashLoss = l.CashLoss,
                NumberOfInstallments = l.NbOfInstallments ?? 0,
                NumberOfReinstatements = l.ReinstatementCounter ?? 0,
                Installments = l.Installments.OrderBy(i => i.Sequence).Select(i => new XolInstallmentDto(i.Sequence, i.ExpectedSettlementDate, i.Amount, i.SettlementDate)).ToList(),
                Reinstatements = l.Reinstatements.OrderBy(i => i.Sequence).Select(i => new XolReinstatementDto(i.Sequence, i.Condition)).ToList()
            };
            return new XolLayerResponse(l.IdContractNonprop, l.Version, l.LayerNumber ?? 0, detail, XolCalculations.Capacity(l.LayerLimit, l.Retention), XolCalculations.Rol(l.AdjustablePremiumRatePct, l.Epi, l.LayerLimit), share, Due(l.Capacity), Due(l.LayerLimit), Due(l.Retention), Due(l.Epi), Due(l.Mdp), Due(l.CashLoss), detail.Installments.Select(i => new XolInstallmentResponse(i, XolCalculations.InstallmentStatus(i.ExpectedSettlementDate, i.SettlementDate, DateOnly.FromDateTime(DateTime.UtcNow)), Due(i.Amount))).ToArray(), Adjustments: l.Adjustments.OrderByDescending(a => a.CreatedAt).ThenByDescending(a => a.Id)
                .Select(a => new XolAdjustmentDto(a.Id, a.LayerId, a.Epi, a.AchievedPremium, a.AdjustableRatePct, a.Mdp, a.Loading,
                    a.GrossAdjustedPremium, a.AdditionalPremium, a.CurrencyCode, a.CurrencyDecimalPlaces, DateTime.SpecifyKind(a.CreatedAt, DateTimeKind.Utc))).ToArray());
        }).ToArray();
        var current=Array.FindIndex(layers,l=>l.Id==t.ActiveLayerId);if(current<0)current=0;
        var operational=c.Status=="Bound"&&(FrontOfficerAccessRules.IsBackOfficer(user)||FrontOfficerAccessRules.IsFrontOfficer(user)&&c.IdUser==user.Id);
        layers=layers.Select((l,index)=>l with{Status=index<current?"Previously active":index==current?"In progress":"Awaiting activation",CanActivate=operational&&index==current+1}).ToArray();
        var main = c.ContractCoverageSelections.Where(s => CoverageConstants.IsMainCoverLevel(s.IdCoverageItemNavigation.CoverageLevel)).OrderByDescending(s => s.IsPrimary).ToArray();
        var details = new XolContractRequest
        {
            Version = t.Version,
            Name = c.Name,
            CounterpartyId = c.IdCounterparty,
            CurrencyId = c.IdCurrency,
            InceptionDate = c.InceptionDate,
            ExpiryDate = c.ExpiryDate,
            ReceptionDate = c.ReceptionDate,
            XolType = t.XolType,
            LossBasis = t.LossBasis,
            TreatyYear = t.TreatyYear,
            TerritoriesExcluded = t.TerritoriesExcluded,
            EventDefinition = t.EventDefinition,
            EventWindow = t.EventWindow,
            Hours = t.Hours,
            WrittenSharePct = c.WrittenSharePctCedent,
            SignedSharePct = c.SignedSharePctCedent,
            ParticipationShareBasis = "Signed",
            Memo = c.MemoText,
            Layers = layers.Select(l => l.Details).ToList(),
            CoverageSelection = main.Length == 0 ? null : new() { PrimaryMainCoverId = main[0].IdCoverageItem, CoverageIds = main.Select(s => s.IdCoverageItem).ToArray(), SectionIds = [], ExtensionIds = [] }
        };
        var panels=c.ContractPanels.Select(panel=>
        {
            decimal? PanelShare(decimal? amount)=>XolCalculations.Share(amount,panel.SignedSharePct,precision);
            var panelLayers=layers.Select(layer=>
            {
                var mdp=PanelShare(layer.Details.Mdp);
                var brokerage=XolCalculations.Share(mdp,panel.BrokeragePct,precision);
                return new XolPanelLayerDto(layer.Id,layer.Number,layer.Status,mdp,brokerage,
                    mdp.HasValue&&brokerage.HasValue?mdp.Value-brokerage.Value:null,
                    PanelShare(layer.Details.Cover),PanelShare(layer.Details.Retention),PanelShare(layer.Capacity),
                    PanelShare(layer.Details.Epi),PanelShare(layer.Details.CashLoss),PanelShare(layer.Details.AnnualTreatyCapacity));
            }).ToArray();
            return new XolPanelDto(panel.IdPanel,panel.IdCounterpartyNavigation.Name,panel.Status,panel.WrittenSharePct,panel.SignedSharePct,
                panel.IdCounterparty,panel.BrokeragePct,panel.PremiumReference,panelLayers);
        }).ToArray();
        return new(c.IdContract, c.Umr, c.Status, c.IdCounterpartyNavigation?.Name, c.IdCurrencyNavigation?.CurrencyCode, precision, Access(c, user, true) == 200, details,
            c.ContractCoverageSelections.Where(s => CoverageConstants.IsMainCoverLevel(s.IdCoverageItemNavigation.CoverageLevel)).Select(s => mapper.Map<XolCoverageDto>(s.IdCoverageItemNavigation)).ToArray(), layers, panels,
            FrontOfficerAccessRules.IsFrontOfficer(user) && c.IdUser==user.Id && c.SignedSharePctCedent is >0 && c.Status is "ReadyForPlacement" or "PlacementInProgress",
            FrontOfficerAccessRules.IsFrontOfficer(user) && c.IdUser==user.Id && c.Status is not ("Cancelled" or "Expired"),
            FrontOfficerAccessRules.IsFrontOfficer(user) && c.IdUser==user.Id && c.Status=="Draft" && !string.IsNullOrWhiteSpace(c.Umr),
            FrontOfficerAccessRules.IsFrontOfficer(user) && c.IdUser==user.Id && c.Status=="PlacementInProgress" && c.ContractPanels.Any(p=>p.Status=="Confirmed"),
            FrontOfficerAccessRules.IsBackOfficer(user), operational, FrontOfficerAccessRules.IsFrontOfficer(user)&&c.IdUser==user.Id&&c.Status is "ReadyForPlacement" or "PlacementInProgress");
    }
}
