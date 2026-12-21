using System.Globalization;
using IRISBackend.Models;

namespace IRISBackend.Services;

/// <summary>Period-based proportional labels; stored numbers continue to identify financial sequence.</summary>
public static class ProportionalStatementNumbering
{
    public static string DisplayNumber(Contract contract, PropStatement statement)
    {
        if (contract.TypeOfBusiness is not (ContractTypeNames.TreatyProportionalSurplus or ContractTypeNames.TreatyProportionalQuotaShare))
            return statement.Number.ToString(CultureInfo.InvariantCulture);
        var siblings = contract.ContractTreatyProp.Statements
            .Where(s => s.PeriodStart == statement.PeriodStart && s.PeriodEnd == statement.PeriodEnd)
            .OrderBy(s => s.Number).ThenBy(s => s.Id).ToArray();
        if (siblings.Length < 2) return statement.Number.ToString(CultureInfo.InvariantCulture);
        var index = Array.FindIndex(siblings, s => s.Id == statement.Id);
        if (index <= 0) return statement.Number.ToString(CultureInfo.InvariantCulture);
        var letters = "";
        for (var ordinal = index; ordinal > 0; ordinal = (ordinal - 1) / 26)
            letters = (char)('a' + (ordinal - 1) % 26) + letters;
        return $"{siblings[0].Number}({letters})";
    }
}
