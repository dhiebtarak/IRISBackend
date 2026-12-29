using IRISBackend.Models;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace IRISBackend.Tests;

public sealed class ReleaseCurrencyDeploymentTests
{
    private static IRISBackendContext Database() => new(new DbContextOptionsBuilder<IRISBackendContext>()
        .UseSqlServer($"Server=(localdb)\\MSSQLLocalDB;Database=IRIS_ReleaseCurrency_{Guid.NewGuid():N};Integrated Security=true;TrustServerCertificate=true").Options);
    private static Task<string> Script() => File.ReadAllTextAsync(Path.Combine(AppContext.BaseDirectory,"Deployment","20261229_release_xof_separate_reference.sql"));

    [Theory]
    [InlineData("FCFA")]
    [InlineData("FFCA")]
    public async Task AddsSeparateXofWithoutChangingLegacyReferencesOrMetadataAndCanRepeat(string code)
    {
        await using var db=Database(); await db.Database.EnsureCreatedAsync();
        try
        {
            var legacy=new Currency { CurrencyCode=code,CurrencySymbol="Legacy CFA",Name="Historical currency",Country="Existing country",DecimalPlaces=0,IsDefault=true,IsActive=true };
            db.Currencies.AddRange(legacy,new Currency { CurrencyCode="TND",CurrencySymbol="DT",Name="Dinar",DecimalPlaces=3,IsActive=true });
            await db.SaveChangesAsync();
            await db.Currencies.Where(c=>c.IdCurrency==legacy.IdCurrency).ExecuteUpdateAsync(u=>u.SetProperty(c=>c.IsActive,false));
            var ids=await db.Currencies.Select(c=>c.IdCurrency).ToArrayAsync();
            var before=await db.Currencies.AsNoTracking().OrderBy(c=>c.IdCurrency).Select(c=>new { c.IdCurrency,c.CurrencyCode,c.CurrencySymbol,c.Name,c.Country,c.DecimalPlaces,c.IsDefault,c.IsActive }).ToArrayAsync();
            await db.Database.ExecuteSqlRawAsync("CREATE TABLE dbo.ReleaseCurrencyLink(Id int PRIMARY KEY,CurrencyId int NOT NULL REFERENCES dbo.CURRENCY(Id_currency),Amount decimal(19,4) NOT NULL)");
            await db.Database.ExecuteSqlInterpolatedAsync($"INSERT dbo.ReleaseCurrencyLink VALUES(1,{legacy.IdCurrency},1234.5678)");
            var script=await Script(); await db.Database.ExecuteSqlRawAsync(script); await db.Database.ExecuteSqlRawAsync(script);
            var xof=await db.Currencies.AsNoTracking().SingleAsync(c=>c.CurrencyCode=="XOF");
            Assert.DoesNotContain(xof.IdCurrency,ids); Assert.Equal("XOF",xof.CurrencySymbol); Assert.Equal(0,xof.DecimalPlaces);Assert.False(xof.IsDefault);Assert.True(xof.IsActive);
            Assert.Equal(3,await db.Currencies.CountAsync());
            var after=await db.Currencies.AsNoTracking().Where(c=>ids.Contains(c.IdCurrency)).OrderBy(c=>c.IdCurrency).Select(c=>new { c.IdCurrency,c.CurrencyCode,c.CurrencySymbol,c.Name,c.Country,c.DecimalPlaces,c.IsDefault,c.IsActive }).ToArrayAsync();
            Assert.Equal(before,after);
            Assert.Equal(1234.5678m,await db.Database.SqlQuery<decimal>($"SELECT Amount AS Value FROM dbo.ReleaseCurrencyLink WHERE CurrencyId={legacy.IdCurrency}").SingleAsync());
        }
        finally { await db.Database.EnsureDeletedAsync(); }
    }

    [Fact]
    public async Task ExistingXofAndFcfaRemainSeparateAndExistingXofMetadataIsPreserved()
    {
        await using var db=Database();await db.Database.EnsureCreatedAsync();
        try
        {
            db.Currencies.AddRange(new Currency {CurrencyCode="FCFA",Name="Legacy",IsActive=true},new Currency {CurrencyCode="XOF",CurrencySymbol="Custom symbol",Name="Configured XOF",Country="Configured country",DecimalPlaces=0,IsDefault=true,IsActive=true});await db.SaveChangesAsync();
            var id=await db.Currencies.Where(c=>c.CurrencyCode=="XOF").Select(c=>c.IdCurrency).SingleAsync();
            await db.Currencies.Where(c=>c.IdCurrency==id).ExecuteUpdateAsync(u=>u.SetProperty(c=>c.IsActive,false));
            var script=await Script();await db.Database.ExecuteSqlRawAsync(script);await db.Database.ExecuteSqlRawAsync(script);
            var xof=await db.Currencies.AsNoTracking().SingleAsync(c=>c.IdCurrency==id);
            Assert.Equal("Configured XOF",xof.Name);Assert.Equal("Custom symbol",xof.CurrencySymbol);Assert.Equal("Configured country",xof.Country);Assert.True(xof.IsDefault);Assert.False(xof.IsActive);Assert.Equal(2,await db.Currencies.CountAsync());
        }
        finally {await db.Database.EnsureDeletedAsync();}
    }

    [Theory]
    [InlineData(true,0,52123)]
    [InlineData(false,2,52124)]
    [InlineData(false,null,52124)]
    public async Task RejectsAmbiguousOrIncompatibleXofWithoutChangingRows(bool duplicate,int? precision,int errorNumber)
    {
        await using var db=Database();await db.Database.EnsureCreatedAsync();
        try
        {
            db.Currencies.AddRange(new Currency {CurrencyCode="FCFA",Name="Legacy",IsActive=true},new Currency {CurrencyCode="XOF",Name="Configured",DecimalPlaces=precision,IsActive=true});
            if(duplicate) db.Currencies.Add(new Currency {CurrencyCode=" xof ",Name="Duplicate",DecimalPlaces=0,IsActive=true});
            await db.SaveChangesAsync();var count=await db.Currencies.CountAsync();var script=await Script();
            var error=await Assert.ThrowsAsync<SqlException>(()=>db.Database.ExecuteSqlRawAsync(script));Assert.Equal(errorNumber,error.Number);
            Assert.Equal(count,await db.Currencies.CountAsync());Assert.Single(await db.Currencies.AsNoTracking().Where(c=>c.CurrencyCode=="FCFA").ToArrayAsync());
        }
        finally {await db.Database.EnsureDeletedAsync();}
    }
}
