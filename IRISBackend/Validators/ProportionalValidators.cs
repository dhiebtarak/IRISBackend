using FluentValidation;using IRISBackend.DTOs;using IRISBackend.Services;
namespace IRISBackend.Validators;
public sealed class PropContractRequestValidator:AbstractValidator<PropContractRequest>
{
 public PropContractRequestValidator()
 {
  RuleFor(x=>x.Kind).Must(k=>k is "QuotaShare" or "Surplus");RuleFor(x=>x.Name).MaximumLength(255);RuleFor(x=>x.Memo).MaximumLength(500);
  RuleFor(x=>x.CommissionType).Must(k=>k is "Fixed" or "SlidingScale");RuleFor(x=>x.ShareBasis).Must(k=>k is "Signed" or "Written");
  RuleFor(x=>x.PremiumBase).Must(k=>k is "Premium" or "EarnedPremium");RuleFor(x=>x.ClaimReserveBase).Must(k=>k is null or "PaidLosses" or "OutstandingClaims" or "IncurredLosses");RuleFor(x=>x.LossRatioBase).Must(k=>k is null or "PaidLosses" or "IncurredLosses" or "OutstandingClaims");
  RuleFor(x=>x.Version).GreaterThanOrEqualTo(0);RuleFor(x=>x.CounterpartyId).GreaterThan(0);RuleFor(x=>x.CurrencyId).GreaterThan(0);RuleFor(x=>x.NumberOfSurplusLines).GreaterThanOrEqualTo(0);
  RuleFor(x=>x).Must(x=>!x.InceptionDate.HasValue||!x.ExpiryDate.HasValue||x.ExpiryDate>=x.InceptionDate).WithMessage("Expiry date must be on or after inception.");
  foreach(var field in new[]{"Capacity","LimitOfLiability","Epi","CedentRetention","MaximumCession","LimitCapacity"})
   RuleFor(x=>x).Must(x=>{var v=(decimal?)typeof(PropContractRequest).GetProperty(field)!.GetValue(x);return !v.HasValue||v>=0&&v<=99999999999999m&&decimal.Round(v.Value,4)==v;}).WithMessage(field+" must be a nonnegative amount with at most four decimal places.");
  When(x=>x.Kind=="Surplus",()=>RuleFor(x=>x).Custom((x,context)=>{try{ProportionalCalculations.ResolveSurplus(x,4);}catch(PropCalculationException e){context.AddFailure("SurplusCalculation",e.Message);}}));
  foreach(var field in new[]{"RetentionPct","CessionPct","CoInsurancePct","StartingCommissionPct","MinimumCommissionPct","MaximumCommissionPct","WrittenSharePct","SignedSharePct"})
   RuleFor(x=>x).Must(x=>{var v=(decimal?)typeof(PropContractRequest).GetProperty(field)!.GetValue(x);return !v.HasValue||v>=0&&v<=100&&decimal.Round(v.Value,8)==v;}).WithMessage(field+" must be a percentage from 0 to 100 with at most eight decimal places.");
  foreach(var field in new[]{"MinimumLossRatioPct","MaximumLossRatioPct"})
   RuleFor(x=>x).Must(x=>{var v=(decimal?)typeof(PropContractRequest).GetProperty(field)!.GetValue(x);return !v.HasValue||v>=0&&v<=99999999999m&&decimal.Round(v.Value,8)==v;}).WithMessage(field+" must be a nonnegative ratio with at most eight decimal places.");
  RuleFor(x=>x).Must(x=>x.CommissionType!="SlidingScale"||!x.MinimumCommissionPct.HasValue||!x.MaximumCommissionPct.HasValue||x.MaximumCommissionPct>=x.MinimumCommissionPct).WithMessage("Maximum commission must be at least minimum commission.");
  RuleFor(x=>x).Must(x=>x.CommissionType!="SlidingScale"||!x.MinimumLossRatioPct.HasValue||!x.MaximumLossRatioPct.HasValue||x.MaximumLossRatioPct>x.MinimumLossRatioPct).WithMessage("Maximum loss ratio must be greater than minimum loss ratio.");
  When(x=>!x.SaveDraft,()=>{
   RuleFor(x=>x.Name).NotEmpty();RuleFor(x=>x.CounterpartyId).NotNull();RuleFor(x=>x.CurrencyId).NotNull();RuleFor(x=>x.InceptionDate).NotNull();RuleFor(x=>x.ExpiryDate).NotNull();RuleFor(x=>x.CoverageSelection).NotNull();
   When(x=>x.Kind=="QuotaShare",()=>{RuleFor(x=>x.Capacity).NotNull().GreaterThan(0);RuleFor(x=>x.RetentionPct).NotNull();RuleFor(x=>x.CessionPct).NotNull();RuleFor(x=>x).Must(x=>x.RetentionPct+x.CessionPct==100m).WithMessage("Retention and cession percentages must total 100%.");});
   When(x=>x.Kind=="Surplus",()=>RuleFor(x=>x).Must(x=>(x.CedentRetention.HasValue?1:0)+(x.MaximumCession.HasValue?1:0)+(x.NumberOfSurplusLines.HasValue?1:0)>=2).WithMessage("Enter any two of cedent retention, maximum cession and number of surplus lines."));
   When(x=>x.CommissionType=="SlidingScale",()=>{RuleFor(x=>x.MinimumCommissionPct).NotNull();RuleFor(x=>x.MaximumCommissionPct).NotNull();RuleFor(x=>x.MinimumLossRatioPct).NotNull();RuleFor(x=>x.MaximumLossRatioPct).NotNull();});
  });
 }
}
