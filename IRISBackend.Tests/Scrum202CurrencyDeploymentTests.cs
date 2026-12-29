using IRISBackend.Models;
using IRISBackend.Repositories;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace IRISBackend.Tests;

public sealed class Scrum202CurrencyDeploymentTests
{
    private static Task<string> Script() => File.ReadAllTextAsync(Path.Combine(AppContext.BaseDirectory, "Deployment", "20261229_scrum202_xof_currency.sql"));

    private static IRISBackendContext CreateDatabase() => new(new DbContextOptionsBuilder<IRISBackendContext>()
        .UseSqlServer($"Server=(localdb)\\MSSQLLocalDB;Database=IRIS_Scrum202Currency_{Guid.NewGuid():N};Integrated Security=true;TrustServerCertificate=true").Options);

    [Theory]
    [InlineData("FCFA", true)]
    [InlineData(" ffca ", false)]
    public async Task RenamePreservesIdentityMetadataAndFinancialReferencesAndIsRepeatable(string alias, bool active)
    {
        await using var db = CreateDatabase();
        await db.Database.EnsureCreatedAsync();
        try
        {
            var legacy = new Currency { CurrencyCode = alias, CurrencySymbol = "legacy", Name = "Existing name", Country = "Existing country", DecimalPlaces = 0, IsDefault = true, IsActive = true };
            db.Currencies.AddRange(legacy, new Currency { CurrencyCode = "TND", CurrencySymbol = "DT", Name = "Dinar", DecimalPlaces = 3, IsActive = true });
            await db.SaveChangesAsync();
            await db.Currencies.Where(c => c.IdCurrency == legacy.IdCurrency).ExecuteUpdateAsync(u => u.SetProperty(c => c.IsActive, active));
            await db.Database.ExecuteSqlRawAsync("CREATE TABLE dbo.Scrum202FinancialReference (Id int PRIMARY KEY, CurrencyId int NOT NULL REFERENCES dbo.CURRENCY(Id_currency), Amount decimal(19,4) NOT NULL)");
            await db.Database.ExecuteSqlInterpolatedAsync($"INSERT dbo.Scrum202FinancialReference VALUES (1, {legacy.IdCurrency}, 1234.5678)");
            var script = await Script();
            await db.Database.ExecuteSqlRawAsync(script);
            await db.Database.ExecuteSqlRawAsync(script);
            var actual = await db.Currencies.AsNoTracking().SingleAsync(c => c.IdCurrency == legacy.IdCurrency);
            Assert.Equal("XOF", actual.CurrencyCode);
            Assert.Equal("XOF", actual.CurrencySymbol);
            Assert.Equal("Existing name", actual.Name);
            Assert.Equal("Existing country", actual.Country);
            Assert.Equal(0, actual.DecimalPlaces);
            Assert.True(actual.IsDefault);
            Assert.Equal(active, actual.IsActive);
            Assert.Equal(2, await db.Currencies.CountAsync());
            var other = await db.Currencies.AsNoTracking().SingleAsync(c => c.CurrencyCode == "TND");
            Assert.Equal("DT", other.CurrencySymbol);
            Assert.Equal(3, other.DecimalPlaces);
            Assert.False(other.IsDefault);
            Assert.Equal(1234.5678m, await db.Database.SqlQuery<decimal>($"SELECT Amount AS Value FROM dbo.Scrum202FinancialReference WHERE CurrencyId = {legacy.IdCurrency}").SingleAsync());
            var exposed = await new ReferenceDataRepository(db).ListActiveCurrenciesAsync();
            Assert.Equal(active, exposed.Any(c => c.IdCurrency == legacy.IdCurrency && c.CurrencyCode == "XOF"));
        }
        finally { await db.Database.EnsureDeletedAsync(); }
    }

    [Theory]
    [InlineData("FCFA,XOF", 52023)]
    [InlineData("FCFA,FFCA", 52022)]
    [InlineData("XOF, xof ", 52022)]
    [InlineData("TND", 52024)]
    [InlineData("XOF", 0)]
    public async Task AmbiguousOrMissingReferencesAbortWithoutChangesAndCanonicalReferenceIsUnchanged(string codes, int expectedError)
    {
        await using var db = CreateDatabase();
        await db.Database.EnsureCreatedAsync();
        try
        {
            foreach (var code in codes.Split(',')) db.Currencies.Add(new Currency { CurrencyCode = code, CurrencySymbol = "preserve", Name = "Existing", IsActive = true });
            await db.SaveChangesAsync();
            var before = await db.Currencies.AsNoTracking().OrderBy(c => c.IdCurrency).Select(c => new { c.IdCurrency, c.CurrencyCode, c.CurrencySymbol }).ToArrayAsync();
            var script = await Script();
            if (expectedError == 0) await db.Database.ExecuteSqlRawAsync(script);
            else Assert.Equal(expectedError, (await Assert.ThrowsAsync<SqlException>(() => db.Database.ExecuteSqlRawAsync(script))).Number);
            var after = await db.Currencies.AsNoTracking().OrderBy(c => c.IdCurrency).Select(c => new { c.IdCurrency, c.CurrencyCode, c.CurrencySymbol }).ToArrayAsync();
            Assert.Equal(before, after);
        }
        finally { await db.Database.EnsureDeletedAsync(); }
    }
}
