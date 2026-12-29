using FluentValidation;
using IRISBackend.DTOs;
using IRISBackend.Services;
namespace IRISBackend.Validators;

public sealed class XolLayerRequestValidator : AbstractValidator<XolLayerRequest>
{
    public XolLayerRequestValidator()
    {
        RuleFor(x => x.Id).GreaterThanOrEqualTo(0); RuleFor(x => x.Version).GreaterThanOrEqualTo(0);
        RuleFor(x => x.Cover).NotNull().GreaterThan(0).LessThanOrEqualTo(99999999999999m);
        RuleFor(x => x.Retention).NotNull().GreaterThanOrEqualTo(0).LessThanOrEqualTo(99999999999999m);
        RuleFor(x => x.Epi).GreaterThanOrEqualTo(0).LessThanOrEqualTo(99999999999999m);
        RuleFor(x => x.Mdp).GreaterThanOrEqualTo(0).LessThanOrEqualTo(99999999999999m);
        RuleFor(x => x.AnnualTreatyCapacity).GreaterThanOrEqualTo(0).LessThanOrEqualTo(99999999999999m);
        RuleFor(x => x.CashLoss).GreaterThanOrEqualTo(0).LessThanOrEqualTo(99999999999999m);
        RuleFor(x => x.AdjustablePremiumRatePct).InclusiveBetween(0, 100).Must(p => !p.HasValue || decimal.Round(p.Value, 8) == p.Value);
        RuleFor(x => x).Must(x => new[] { x.Cover, x.Retention, x.Epi, x.Mdp, x.AnnualTreatyCapacity, x.CashLoss }.All(v => !v.HasValue || decimal.Round(v.Value, 4) == v.Value)).WithMessage("Money amounts support at most four decimal places.");
        RuleFor(x => x).Must(x => !XolCalculations.Rol(x.AdjustablePremiumRatePct, x.Epi, x.Cover).HasValue || XolCalculations.Rol(x.AdjustablePremiumRatePct, x.Epi, x.Cover) <= 99999999999m).WithMessage("Calculated ROL exceeds the supported range.");
        RuleFor(x => x.Capacity).GreaterThanOrEqualTo(0).LessThanOrEqualTo(99999999999999m).Must(v => !v.HasValue || decimal.Round(v.Value,4)==v);
        RuleFor(x => x.Loading).MaximumLength(100);
        RuleFor(x => x.NumberOfInstallments).InclusiveBetween(0, 120);
        RuleFor(x => x.NumberOfReinstatements).InclusiveBetween(0, 100);
        RuleFor(x => x).Must(x => x.Installments != null && x.Installments.All(i => i != null) && x.Installments.Count == x.NumberOfInstallments && x.Installments.Select(i => i.Sequence).Order().SequenceEqual(Enumerable.Range(1, x.NumberOfInstallments))).WithMessage("Installment count and sequence must match their rows.");
        RuleFor(x => x).Must(x => x.Reinstatements != null && x.Reinstatements.All(i => i != null) && x.Reinstatements.Count == x.NumberOfReinstatements && x.Reinstatements.Select(i => i.Sequence).Order().SequenceEqual(Enumerable.Range(1, x.NumberOfReinstatements))).WithMessage("Reinstatement count and sequence must match their rows.");
        RuleForEach(x => x.Installments).ChildRules(v => v.RuleFor(i => i.Amount).GreaterThanOrEqualTo(0).LessThanOrEqualTo(99999999999999m).Must(a => !a.HasValue || decimal.Round(a.Value, 4) == a.Value));
        RuleForEach(x => x.Reinstatements).ChildRules(v => v.RuleFor(i => i.Condition).Must(c => XolCalculations.ReinstatementConditions.Contains(c)));
    }
}
public sealed class XolContractRequestValidator : AbstractValidator<XolContractRequest>
{
    public XolContractRequestValidator()
    {
        RuleFor(x => x.Name).MaximumLength(255); RuleFor(x => x.Memo).MaximumLength(500);
        RuleFor(x => x.XolType).MaximumLength(50); RuleFor(x => x.LossBasis).MaximumLength(50);
        RuleFor(x => x.TerritoriesExcluded).MaximumLength(4000); RuleFor(x => x.EventDefinition).MaximumLength(4000);
        RuleFor(x => x.EventWindow).MaximumLength(255); RuleFor(x => x.Hours).InclusiveBetween(1, 8760);
        RuleFor(x => x.TreatyYear).InclusiveBetween(1900, 9999); RuleFor(x => x.CounterpartyId).GreaterThan(0); RuleFor(x => x.CurrencyId).GreaterThan(0);
        RuleFor(x => x.WrittenSharePct).InclusiveBetween(0, 100).Must(p => !p.HasValue || decimal.Round(p.Value, 8) == p.Value); RuleFor(x => x.SignedSharePct).InclusiveBetween(0, 100).Must(p => !p.HasValue || decimal.Round(p.Value, 8) == p.Value);
        RuleFor(x => x.ParticipationShareBasis).Must(x => x is null or "Written" or "Signed");
        RuleFor(x => x).Must(x => !x.InceptionDate.HasValue || !x.ExpiryDate.HasValue || x.ExpiryDate >= x.InceptionDate).WithMessage("Expiry date must be on or after inception date.");
        RuleFor(x => x.Layers).Cascade(CascadeMode.Stop).NotNull().Must(x => x.Count <= 100);
        RuleForEach(x => x.Layers).NotNull().SetValidator(new XolLayerRequestValidator());
        When(x => !x.SaveDraft, () =>
        {
            RuleFor(x => x.Name).NotEmpty(); RuleFor(x => x.CounterpartyId).NotNull(); RuleFor(x => x.CurrencyId).NotNull();
            RuleFor(x => x.InceptionDate).NotNull(); RuleFor(x => x.ExpiryDate).NotNull(); RuleFor(x => x.LossBasis).NotEmpty();
            RuleFor(x => x.CoverageSelection).NotNull(); RuleFor(x => x.Layers).NotEmpty();
        });
    }
}
