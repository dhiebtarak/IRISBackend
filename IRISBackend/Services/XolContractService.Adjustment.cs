using IRISBackend.DTOs;
using IRISBackend.Models;
using Microsoft.EntityFrameworkCore;

namespace IRISBackend.Services;

public sealed partial class XolContractService
{
    public Task<ServiceResult<XolContractResponse>> ApplyAdjustmentAsync(int id, int layerId, XolAdjustmentRequest request, CancellationToken ct)
        => MutateXol(id, request.Version, false, async (contract, user) =>
        {
            if (db is null) throw new InvalidOperationException("Database context is required for adjustment history.");
            if (contract.Status != "Bound") throw new XolWorkflowException("Year-end adjustments require a Bound contract.");
            var layer = contract.ContractTreatyNonprops.SingleOrDefault(l => l.IsActive && l.IdContractNonprop == layerId);
            if (layer is null) throw new XolWorkflowException("Layer was not found on this contract.", 404);
            if (request.AchievedPremium is null or < 0 or > 99999999999999m ||
                decimal.Round(request.AchievedPremium.Value, 4) != request.AchievedPremium.Value)
                throw new XolWorkflowException("Enter achieved premium from zero to 99999999999999 with at most four decimal places.", 400);
            decimal? Resolve(decimal? stored,decimal? supplied,string name,int places,decimal maximum)
            {
                if(supplied.HasValue&&(supplied<0||supplied>maximum||decimal.Round(supplied.Value,places)!=supplied.Value))
                    throw new XolWorkflowException($"Enter a valid {name} with at most {places} decimal places.",400);
                if(stored.HasValue&&supplied.HasValue&&stored!=supplied)
                    throw new XolWorkflowException($"Existing {name} is read-only; only missing layer information may be completed.",400);
                return stored??supplied;
            }
            var completed=new XolLayerRequest
            {
                Epi=Resolve(layer.Epi,request.Epi,"EPI",4,99999999999999m),
                Mdp=Resolve(layer.Mdp,request.Mdp,"MDP",4,99999999999999m),
                AdjustablePremiumRatePct=Resolve(layer.AdjustablePremiumRatePct,request.AdjustableRatePct,"adjustable rate",8,100m),
                Loading=layer.Loading
            };
            try{XolLayerNormalizer.Normalize(completed);}catch(ArgumentException error){throw new XolWorkflowException(error.Message,400);}
            if(completed.Epi is <0 or >99999999999999m || completed.Mdp is null or <0 or >99999999999999m || completed.AdjustablePremiumRatePct is null or <0 or >100m)
                throw new XolWorkflowException("Complete the missing adjustable rate and MDP with valid values before applying.",400);
            var completedRol=XolCalculations.Rol(completed.AdjustablePremiumRatePct,completed.Epi,layer.LayerLimit);
            if(completedRol is >99999999999m)throw new XolWorkflowException("Calculated ROL exceeds the supported range.",400);
            var newMdp=!layer.Mdp.HasValue&&completed.Mdp.HasValue;
            if(newMdp&&(layer.Installments.Any(row=>row.SettlementDate.HasValue)||await db.Invoices.AnyAsync(invoice=>invoice.IdContract==id,ct)||await db.PremiumRefs.AnyAsync(closing=>closing.IdContract==id,ct)))
                throw new XolWorkflowException("Missing MDP cannot be added after settlement, invoicing or closing; a reviewed financial correction is required.");
            var changed=layer.Epi!=completed.Epi||layer.Mdp!=completed.Mdp||layer.AdjustablePremiumRatePct!=completed.AdjustablePremiumRatePct;
            layer.Epi=completed.Epi;layer.Mdp=completed.Mdp;layer.AdjustablePremiumRatePct=completed.AdjustablePremiumRatePct;
            if(changed){layer.Version++;layer.UpdatedAt=DateTime.UtcNow;layer.UpdatedBy=user.Id;layer.RateOnLinePct=completedRol;}
            if(newMdp)RefreshPlacementAmounts(contract);
            if (layer.AdjustablePremiumRatePct is null or < 0 or > 100 || layer.Mdp is null or < 0 or > 99999999999999m)
                throw new XolWorkflowException("The layer needs a valid adjustable premium rate and MDP before adjustment.", 400);
            var precision = Math.Clamp(contract.IdCurrencyNavigation?.DecimalPlaces ?? 2, 0, 4);
            // The confirmed rate already includes loading. EPI is context, never a second threshold or multiplier.
            var result = XolCalculations.Adjustment(request.AchievedPremium.Value, layer.AdjustablePremiumRatePct.Value, layer.Mdp.Value, precision);
            layer.Adjustments.Add(new XolLayerAdjustment
            {
                ContractVersion = contract.XolTerms!.Version,
                LayerVersion = layer.Version,
                Epi = layer.Epi,
                AchievedPremium = request.AchievedPremium.Value,
                AdjustableRatePct = layer.AdjustablePremiumRatePct.Value,
                Mdp = layer.Mdp.Value,
                Loading = layer.Loading,
                GrossAdjustedPremium = result.Gross,
                AdditionalPremium = result.Additional,
                CurrencyCode = contract.IdCurrencyNavigation?.CurrencyCode ?? "",
                CurrencyDecimalPlaces = precision,
                CreatedAt = DateTime.UtcNow,
                CreatedBy = user.Id
            });

        }, ct);
}
