using System.Net;
using System.Net.Http.Headers;
using System.Security.Claims;
using System.Text;
using IRISBackend.Controllers;
using IRISBackend.DTOs;
using IRISBackend.Services;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Hosting.Server;
using Microsoft.AspNetCore.Hosting.Server.Features;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;
using Xunit;

namespace IRISBackend.Tests;

public sealed class CoverageCatalogHttpAuthorizationTests
{
    [Theory]
    [InlineData("Contracts", "Employee", HttpStatusCode.OK)]
    [InlineData("BackOffice", "Employee", HttpStatusCode.OK)]
    [InlineData("Encaissement", "Employee", HttpStatusCode.Forbidden)]
    [InlineData("Claims", "Employee", HttpStatusCode.Forbidden)]
    [InlineData(null, "Employee", HttpStatusCode.Forbidden)]
    [InlineData("Contracts", "Admin", HttpStatusCode.Forbidden)]
    [InlineData("BackOffice", "Admin", HttpStatusCode.Forbidden)]
    [InlineData(null, null, HttpStatusCode.Unauthorized)]
    public async Task CoverageReadsUseContractReadAccessOnBothEndpoints(
        string? module, string? role, HttpStatusCode expected)
    {
        var builder = WebApplication.CreateBuilder(new WebApplicationOptions { EnvironmentName = "Testing" });
        builder.WebHost.UseUrls("http://127.0.0.1:0");
        var key = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(new string('c', 64)));
        builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme).AddJwtBearer(options =>
        {
            options.MapInboundClaims = false;
            options.TokenValidationParameters = new()
            {
                ValidateAudience = false, ValidateIssuer = false, ValidateIssuerSigningKey = true,
                IssuerSigningKey = key, RoleClaimType = ClaimTypes.Role, ClockSkew = TimeSpan.Zero
            };
        });
        builder.Services.AddAuthorization(options =>
        {
            // Match the established module policies; exercise the real MVC controller metadata.
            options.AddPolicy(ModuleAccessCatalog.Policy(ModuleAccessCatalog.Contracts), policy =>
                policy.RequireAssertion(context => !context.User.IsInRole(IdentityRoles.Admin) &&
                    context.User.HasClaim(ModuleAccessCatalog.ClaimType, ModuleAccessCatalog.Contracts)));
            options.AddPolicy(ModuleAccessCatalog.ContractReadPolicy, policy =>
                policy.RequireAssertion(context => !context.User.IsInRole(IdentityRoles.Admin) &&
                    (context.User.HasClaim(ModuleAccessCatalog.ClaimType, ModuleAccessCatalog.Contracts) ||
                     context.User.HasClaim(ModuleAccessCatalog.ClaimType, ModuleAccessCatalog.BackOffice))));
        });
        var catalog = new CatalogStub();
        builder.Services.AddSingleton<ICoverageCatalogService>(catalog);
        builder.Services.AddControllers().AddApplicationPart(typeof(CoverageCatalogController).Assembly);
        await using var app = builder.Build();
        app.UseAuthentication();
        app.UseAuthorization();
        app.MapControllers();
        await app.StartAsync();
        try
        {
            var address = app.Services.GetRequiredService<IServer>()
                .Features.Get<IServerAddressesFeature>()!.Addresses.Single();
            using var client = new HttpClient { BaseAddress = new(address) };
            if (role is not null)
            {
                var claims = new List<Claim> { new(ClaimTypes.NameIdentifier, "catalog-test"), new(ClaimTypes.Role, role) };
                if (module is not null) claims.Add(new(ModuleAccessCatalog.ClaimType, module));
                var token = new JsonWebTokenHandler().CreateToken(new SecurityTokenDescriptor
                {
                    Subject = new ClaimsIdentity(claims), Expires = DateTime.UtcNow.AddMinutes(5),
                    SigningCredentials = new(key, SecurityAlgorithms.HmacSha256)
                });
                client.DefaultRequestHeaders.Authorization = new("Bearer", token);
            }
            foreach (var path in new[] { "/api/coverage-catalog/main-covers", "/api/coverage-catalog/1/children?level=SECTION" })
            {
                using var response = await client.GetAsync(path);
                Assert.Equal(expected, response.StatusCode);
                if (expected == HttpStatusCode.OK) Assert.Equal("[]", await response.Content.ReadAsStringAsync());
            }
            Assert.Equal(expected == HttpStatusCode.OK ? 2 : 0, catalog.Calls);
        }
        finally { await app.StopAsync(); }
    }

    private sealed class CatalogStub : ICoverageCatalogService
    {
        public int Calls { get; private set; }
        public Task<ServiceResult<IEnumerable<CoverageCatalogItemDto>>> GetMainCoversAsync(CancellationToken cancellationToken = default)
        {
            Calls++;
            return Task.FromResult(ServiceResult<IEnumerable<CoverageCatalogItemDto>>.Success([]));
        }
        public Task<ServiceResult<IEnumerable<CoverageCatalogItemDto>>> GetChildrenAsync(
            int parentCoverageItemId, string? level, CancellationToken cancellationToken = default)
        {
            Calls++;
            return Task.FromResult(ServiceResult<IEnumerable<CoverageCatalogItemDto>>.Success([]));
        }
    }
}
