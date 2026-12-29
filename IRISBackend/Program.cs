using IRISBackend.DTOs;
using IRISBackend.Middleware;
using IRISBackend.Models;
using IRISBackend.Repositories;
using IRISBackend.Services;
using IRISBackend.Validators;
using FluentValidation;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.DataProtection;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.Tokens;
using Microsoft.OpenApi;
using Microsoft.Extensions.Logging;
using System.Text;
using System.Reflection;
using System.Net;
using System.Security.Claims;

var builder = WebApplication.CreateBuilder(args);

builder.Logging.ClearProviders();
builder.Logging.AddConsole();
builder.Logging.AddDebug();

builder.Services.AddControllersWithViews()
    .ConfigureApiBehaviorOptions(options =>
    {
        options.InvalidModelStateResponseFactory = context =>
        {
            if (context.HttpContext.Request.Path.StartsWithSegments("/api/contracts/facultative"))
            {
                var invalidKeys = context.ModelState
                    .Where(entry => entry.Value?.Errors.Count > 0)
                    .Select(entry => NormalizeContractModelStateKey(entry.Key))
                    .Distinct()
                    .ToArray();
                context.HttpContext.RequestServices.GetRequiredService<ILoggerFactory>()
                    .CreateLogger("FacultativeContractModelBinding")
                    .LogWarning("Facultative contract request rejected during model binding. TraceId={TraceId}, Fields={Fields}",
                        context.HttpContext.TraceIdentifier, string.Join(",", invalidKeys));

                var fieldErrors = context.ModelState
                    .Where(entry => entry.Value?.Errors.Count > 0)
                    .SelectMany(entry => entry.Value!.Errors.Select(error => new ContractFieldError(
                        NormalizeContractModelStateKey(entry.Key), error.ErrorMessage)));

                return new BadRequestObjectResult(ContractValidationErrorResponseDto.From(fieldErrors));
            }

            var errors = context.ModelState
                .Where(entry => entry.Value?.Errors.Count > 0)
                .SelectMany(entry => entry.Value!.Errors.Select(error =>
                {
                    var fieldName = NormalizeModelStateKey(entry.Key);
                    return string.IsNullOrWhiteSpace(fieldName)
                        ? error.ErrorMessage
                        : $"{fieldName}: {error.ErrorMessage}";
                }))
                .Where(message => !string.IsNullOrWhiteSpace(message));

            return new BadRequestObjectResult(new ApiErrorResponseDto
            {
                Message = "Validation failed.",
                Errors = errors
            });
        };
    });

builder.Services.AddEndpointsApiExplorer();
builder.Services.AddSwaggerGen(options =>
{
    options.AddSecurityDefinition("Bearer", new OpenApiSecurityScheme
    {
        Type = SecuritySchemeType.Http,
        Scheme = "bearer",
        BearerFormat = "JWT",
        Name = "Authorization",
        In = ParameterLocation.Header,
        Description = "Enter the JWT token returned by /api/auth/login. Swagger will send it as: Authorization: Bearer {token}"
    });

    options.AddSecurityRequirement(document => new OpenApiSecurityRequirement
    {
        [new OpenApiSecuritySchemeReference("Bearer", document, null)] = []
    });

    var xmlFile = $"{Assembly.GetExecutingAssembly().GetName().Name}.xml";
    var xmlPath = Path.Combine(AppContext.BaseDirectory, xmlFile);
    if (File.Exists(xmlPath))
    {
        options.IncludeXmlComments(xmlPath, includeControllerXmlComments: true);
    }
});
builder.Services.AddAutoMapper(_ => { }, typeof(Program).Assembly);
builder.Services.AddValidatorsFromAssemblyContaining<CounterpartyCreateDtoValidator>();
builder.Services.Configure<CounterpartyAttachmentStorageOptions>(
    builder.Configuration.GetSection(CounterpartyAttachmentStorageOptions.SectionName));
builder.Services.Configure<DocumentStorageOptions>(
    builder.Configuration.GetSection(DocumentStorageOptions.SectionName));
builder.Services.AddOptions<IrisInvoiceBrandingOptions>()
    .Bind(builder.Configuration.GetSection(IrisInvoiceBrandingOptions.SectionName))
    .Validate(options => !string.IsNullOrWhiteSpace(options.CompanyName), "IrisInvoiceBranding:CompanyName is required.")
    .Validate(options => !string.IsNullOrWhiteSpace(options.AddressLine1), "IrisInvoiceBranding:AddressLine1 is required.")
    .Validate(options => !string.IsNullOrWhiteSpace(options.AddressLine2), "IrisInvoiceBranding:AddressLine2 is required.")
    .Validate(options => !string.IsNullOrWhiteSpace(options.Phone), "IrisInvoiceBranding:Phone is required.")
    .Validate(options => !string.IsNullOrWhiteSpace(options.TaxIdentifier), "IrisInvoiceBranding:TaxIdentifier is required.")
    .Validate(options => !string.IsNullOrWhiteSpace(options.CommercialRegister), "IrisInvoiceBranding:CommercialRegister is required.")
    .ValidateOnStart();
builder.Services
    .AddOptions<IrisBankAccountsOptions>()
    .Bind(builder.Configuration.GetSection("IrisBankAccounts"));

builder.Services.AddDbContext<IRISBackendContext>(options =>
    options.UseSqlServer(builder.Configuration.GetConnectionString("DevDB")));
builder.Services.AddDbContext<AppIdentityContext>(options =>
    options.UseSqlServer(builder.Configuration.GetConnectionString("DevDB")));

builder.Services.Configure<ForwardedHeadersOptions>(options =>
{
    options.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
    options.ForwardLimit = 1;

    var knownProxy = builder.Configuration["ForwardedHeaders:KnownProxy"];
    if (IPAddress.TryParse(knownProxy, out var proxyAddress))
    {
        options.KnownProxies.Add(proxyAddress);
    }
});

var dataProtectionKeysPath = builder.Configuration["DataProtection:KeysPath"];
if (!string.IsNullOrWhiteSpace(dataProtectionKeysPath))
{
    Directory.CreateDirectory(dataProtectionKeysPath);
    builder.Services.AddDataProtection()
        .PersistKeysToFileSystem(new DirectoryInfo(dataProtectionKeysPath));
}

builder.Services
    .AddIdentity<ApplicationUser, IdentityRole>(options =>
    {
        options.Password.RequireDigit = false;
        options.Password.RequireUppercase = false;
        options.Password.RequireLowercase = false;
        options.User.RequireUniqueEmail = true;
    })
    .AddEntityFrameworkStores<AppIdentityContext>()
    .AddDefaultTokenProviders();

var jwtIssuer = builder.Configuration["Jwt:Issuer"];
var jwtAudience = builder.Configuration["Jwt:Audience"];
var jwtSigningKey = builder.Configuration["Jwt:SigningKey"];

if (string.IsNullOrWhiteSpace(jwtIssuer) ||
    string.IsNullOrWhiteSpace(jwtAudience) ||
    string.IsNullOrWhiteSpace(jwtSigningKey))
{
    throw new InvalidOperationException("JWT settings are not configured.");
}

builder.Services
    .AddAuthentication(options =>
    {
        options.DefaultAuthenticateScheme = JwtBearerDefaults.AuthenticationScheme;
        options.DefaultChallengeScheme = JwtBearerDefaults.AuthenticationScheme;
    })
    .AddJwtBearer(options =>
    {
        options.MapInboundClaims = false;
        options.TokenValidationParameters = new TokenValidationParameters
        {
            ValidateIssuer = true,
            ValidateAudience = true,
            ValidateLifetime = true,
            ValidateIssuerSigningKey = true,
            ValidIssuer = jwtIssuer,
            ValidAudience = jwtAudience,
            IssuerSigningKey = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(jwtSigningKey)),
            ClockSkew = TimeSpan.Zero
        };
        options.Events = new JwtBearerEvents
        {
            OnAuthenticationFailed = SessionAuthenticationResponses.AuthenticationFailed,
            OnChallenge = SessionAuthenticationResponses.Challenge,
            OnTokenValidated = async context =>
            {
                var principal = context.Principal;
                var userId = principal?.FindFirstValue(ClaimTypes.NameIdentifier) ?? principal?.FindFirstValue("sub");
                if (string.IsNullOrWhiteSpace(userId))
                {
                    context.Fail("The authenticated user could not be resolved.");
                    return;
                }

                var sessionService = context.HttpContext.RequestServices.GetRequiredService<AuthSessionService>();
                var sid = principal?.FindFirstValue("sid");
                var logout = context.HttpContext.Request.Path.Equals("/api/auth/logout", StringComparison.OrdinalIgnoreCase)
                    && HttpMethods.IsPost(context.HttpContext.Request.Method);
                var failure = await sessionService.ValidationFailureAsync(sid, userId, logout, context.HttpContext.RequestAborted);
                if (failure is not null)
                {
                    context.HttpContext.Items[SessionAuthenticationResponses.FailureKey] = failure;
                    context.Fail("The session is unavailable."); return;
                }
                if (context.HttpContext.Request.Path.StartsWithSegments("/api") && !context.HttpContext.Request.Path.StartsWithSegments("/api/health") && !logout)
                    await sessionService.TouchAsync(sid!, context.HttpContext.RequestAborted);
                var userManager = context.HttpContext.RequestServices.GetRequiredService<UserManager<ApplicationUser>>();
                var user = await userManager.FindByIdAsync(userId);
                if (user is null || await userManager.IsLockedOutAsync(user))
                {
                    context.Fail("The account is unavailable.");
                    return;
                }

                foreach (var identity in principal!.Identities)
                {
                    foreach (var stale in identity.FindAll(ModuleAccessCatalog.ClaimType).ToArray()) identity.RemoveClaim(stale);
                    foreach (var staleRole in identity.FindAll(ClaimTypes.Role).ToArray()) identity.RemoveClaim(staleRole);
                }

                var targetIdentity = principal.Identities.FirstOrDefault(identity => identity.IsAuthenticated);
                var currentRoles = await userManager.GetRolesAsync(user);
                foreach (var role in currentRoles) targetIdentity?.AddClaim(new System.Security.Claims.Claim(ClaimTypes.Role, role));

                IReadOnlyList<string> modules;
                if (await userManager.IsInRoleAsync(user, IdentityRoles.Admin))
                {
                    modules = [];
                }
                else
                {
                    var claims = await userManager.GetClaimsAsync(user);
                    modules = claims.Any(claim => claim.Type == ModuleAccessCatalog.ConfigurationClaimType)
                        ? claims.Where(claim => claim.Type == ModuleAccessCatalog.ClaimType)
                            .Select(claim => claim.Value).Where(ModuleAccessCatalog.IsValid)
                            .Select(ModuleAccessCatalog.Canonicalize).Distinct(StringComparer.OrdinalIgnoreCase).ToArray()
                        : ModuleAccessCatalog.LegacyModules(user.Department, user.Position);
                }

                foreach (var module in modules) targetIdentity?.AddClaim(new System.Security.Claims.Claim(ModuleAccessCatalog.ClaimType, module));
            }
        };
    });

builder.Services.AddAuthorization(options =>
{
    foreach (var module in ModuleAccessCatalog.All)
    {
        options.AddPolicy(ModuleAccessCatalog.Policy(module), policy => policy.RequireAssertion(context =>
            !context.User.IsInRole(IdentityRoles.Admin) && (
            context.User.HasClaim(ModuleAccessCatalog.ClaimType, module))));
    }
    options.AddPolicy(ModuleAccessCatalog.CounterpartyReadPolicy, policy => policy.RequireAssertion(context =>
        !context.User.IsInRole(IdentityRoles.Admin) && ( new[]
        {
            ModuleAccessCatalog.Counterparties, ModuleAccessCatalog.Contracts,
            ModuleAccessCatalog.BackOffice, ModuleAccessCatalog.Encaissement,
            ModuleAccessCatalog.Decaissement, ModuleAccessCatalog.CounterpartyBankAccounts
        }.Any(module => context.User.HasClaim(ModuleAccessCatalog.ClaimType, module)))));
    options.AddPolicy(ModuleAccessCatalog.ContractReadPolicy, policy => policy.RequireAssertion(context =>
        !context.User.IsInRole(IdentityRoles.Admin) && (
        context.User.HasClaim(ModuleAccessCatalog.ClaimType, ModuleAccessCatalog.Contracts) ||
        context.User.HasClaim(ModuleAccessCatalog.ClaimType, ModuleAccessCatalog.BackOffice))));
    options.AddPolicy("Module:ReceiptDocuments", policy => policy.RequireAssertion(context =>
        !context.User.IsInRole(IdentityRoles.Admin) && (
        context.User.HasClaim(ModuleAccessCatalog.ClaimType, ModuleAccessCatalog.BackOffice) ||
        context.User.HasClaim(ModuleAccessCatalog.ClaimType, ModuleAccessCatalog.Encaissement))));
    options.AddPolicy("Module:FinancialAccountAccess", policy => policy.RequireAssertion(context =>
        !context.User.IsInRole(IdentityRoles.Admin) && ( new[]
        {
            ModuleAccessCatalog.Encaissement, ModuleAccessCatalog.Decaissement,
            ModuleAccessCatalog.CounterpartyBankAccounts
        }.Any(module => context.User.HasClaim(ModuleAccessCatalog.ClaimType, module)))));
    options.AddPolicy("Module:ReferenceData", policy => policy.RequireAssertion(context =>
        !context.User.IsInRole(IdentityRoles.Admin) && ( ModuleAccessCatalog.All
            .Where(module => module != ModuleAccessCatalog.Claims)
            .Any(module => context.User.HasClaim(ModuleAccessCatalog.ClaimType, module)))));
});

builder.Services.AddDistributedMemoryCache(); // Replace IDistributedCache with a shared provider before running multiple instances.
builder.Services.AddOptions<AccessActivityOptions>().Bind(builder.Configuration.GetSection("AccessActivity"))
    .Validate(o => o.RetentionDays >= 1 && o.RetentionDays <= 3650 && o.ValidationCacheSeconds >= 1 && o.ValidationCacheSeconds <= 30,
        "AccessActivity retention must be 1-3650 days and validation cache 1-30 seconds.").ValidateOnStart();
builder.Services.AddScoped<AuthSessionService>();
builder.Services.AddScoped<AccessActivityService>();
builder.Services.AddHostedService<AccessActivityWorker>();
builder.Services.AddScoped<XolInstallmentFollowupService>();
builder.Services.AddHostedService<XolInstallmentReminderWorker>();
builder.Services.AddScoped<IAuthService, AuthService>();
builder.Services.AddScoped<ITokenService, TokenService>();
builder.Services.AddScoped<UserService>();
builder.Services.AddScoped<IUserService>(services => services.GetRequiredService<UserService>());
builder.Services.AddScoped<IAdminUserManagementService>(services => services.GetRequiredService<UserService>());
builder.Services.AddScoped<IWorkspaceAccessService, WorkspaceAccessService>();
builder.Services.AddScoped<ILoginAuditService, LoginAuditService>();
builder.Services.AddScoped<ICounterpartyService, CounterpartyService>();
builder.Services.AddScoped<ICounterpartyAttachmentStorageService, CounterpartyAttachmentStorageService>();
builder.Services.AddScoped<IDocumentStorageService, DocumentStorageService>();
builder.Services.AddScoped<IDocumentAttachmentService, DocumentAttachmentService>();
builder.Services.AddScoped<IReferenceDataService, ReferenceDataService>();
builder.Services.AddScoped<IFacultativeContractService, FacultativeContractService>();
builder.Services.AddScoped<IContractUmrGenerator, ContractUmrGenerator>();
builder.Services.AddScoped<IContractReadService, ContractReadService>();
builder.Services.AddScoped<IContractPlacementService, ContractPlacementService>();
builder.Services.AddSingleton<PremiumCalculationService>();
builder.Services.AddScoped<FacultativePanelFinancialRepairService>();
builder.Services.AddScoped<ICoverageCatalogService, CoverageCatalogService>();
builder.Services.AddScoped<ICoverageSelectionService, CoverageSelectionService>();
builder.Services.AddScoped<IFinancialWorkflowService, FinancialWorkflowService>();
builder.Services.AddScoped(typeof(IGenericRepository<>), typeof(GenericRepository<>));
builder.Services.AddScoped<IDocumentAttachmentRepository, DocumentAttachmentRepository>();
builder.Services.AddScoped<ILoginAuditRepository, LoginAuditRepository>();
builder.Services.AddScoped<ICounterpartyRepository, CounterpartyRepository>();
builder.Services.AddScoped<IReferenceDataRepository, ReferenceDataRepository>();
builder.Services.AddScoped<IContractRepository, ContractRepository>();
builder.Services.AddScoped<IXolContractService, XolContractService>();
builder.Services.AddScoped<ProportionalRepository>();
builder.Services.AddScoped<ProportionalContractService>();
builder.Services.AddHostedService<ProportionalClosingReminderService>();
builder.Services.AddHostedService<ProportionalStatementDueNotificationService>();
builder.Services.AddScoped<StatementFrequencyCalculator>();
builder.Services.AddScoped<StatementCalculationService>();
builder.Services.AddScoped<SlidingScaleCommissionCalculator>();
builder.Services.AddScoped<ProfitCommissionCalculator>();
builder.Services.AddScoped<ReserveCalculationService>();
builder.Services.AddScoped<DeficitCarryForwardService>();
builder.Services.AddScoped<ReinsurerClosingCalculationService>();
builder.Services.AddScoped<IContractPlacementRepository, ContractPlacementRepository>();
builder.Services.AddScoped<ICoverageRepository, CoverageRepository>();
builder.Services.AddHttpContextAccessor();

builder.Services.AddCors(options =>
{
    options.AddDefaultPolicy(policy =>
    {
        policy.WithOrigins("http://localhost:4200")
              .AllowAnyHeader()
              .AllowAnyMethod()
              .WithExposedHeaders(
                  "Content-Disposition",
                  "X-Financial-Note-Type",
                  "X-Financial-Note-Reference",
                  "X-PDF-Template-Version");
    });
});

var app = builder.Build();

var irisBankAccountOptions = app.Services
    .GetRequiredService<Microsoft.Extensions.Options.IOptions<IrisBankAccountsOptions>>()
    .Value;
var configuredIrisBankAccounts = irisBankAccountOptions.Accounts ?? [];
var activeIrisBankAccounts = configuredIrisBankAccounts.Where(account => account.IsActive).ToList();
app.Logger.LogInformation(
    "IRIS bank-account configuration: Environment={Environment}, Section={Section}, SectionExists={SectionExists}, ConfiguredAccounts={ConfiguredAccounts}, ActiveAccounts={ActiveAccounts}, AccountMetadata={AccountMetadata}",
    app.Environment.EnvironmentName,
    IrisBankAccountsOptions.SectionName,
    builder.Configuration.GetSection(IrisBankAccountsOptions.SectionName).Exists(),
    configuredIrisBankAccounts.Count,
    activeIrisBankAccounts.Count,
    string.Join("; ", activeIrisBankAccounts.Select((account, index) =>
        $"Currency={account.Currency},DisplayOrder={account.DisplayOrder ?? index}," +
        $"AccountHolderPresent={!string.IsNullOrWhiteSpace(account.AccountHolder)}," +
        $"BankNamePresent={!string.IsNullOrWhiteSpace(account.BankName)}," +
        $"RoutingPresent={!string.IsNullOrWhiteSpace(account.Rib) || !string.IsNullOrWhiteSpace(account.Iban)}," +
        $"SwiftBicPresent={!string.IsNullOrWhiteSpace(account.SwiftBic)}")));

if (args.Contains("--bootstrap-admin", StringComparer.OrdinalIgnoreCase))
{
    await BootstrapDeploymentAdminAsync(app.Services);
    return;
}

app.UseForwardedHeaders();
app.UseMiddleware<ExceptionHandlingMiddleware>();
app.UseMiddleware<RequestLoggingMiddleware>();

var enableHttpsRedirection = builder.Configuration.GetValue("Security:EnableHttpsRedirection", true);
if (app.Environment.IsDevelopment())
{
    app.UseSwagger();
    app.UseSwaggerUI();
}
else if (enableHttpsRedirection)
{
    app.UseHsts();
    app.UseHttpsRedirection();
}
app.UseStaticFiles();

app.UseRouting();
app.UseCors();

app.UseAuthentication();
app.UseAuthorization();

app.MapControllers();
app.MapGet("/health/live", () => Results.Ok(new { status = "Healthy" }))
    .AllowAnonymous();
app.MapGet("/health/ready", async (IRISBackendContext db, CancellationToken cancellationToken) =>
{
    if (await db.Database.CanConnectAsync(cancellationToken))
    {
        return (IResult)Results.Ok(new { status = "Ready" });
    }

    return Results.StatusCode(StatusCodes.Status503ServiceUnavailable);
}).AllowAnonymous();
app.MapControllerRoute(
    name: "default",
    pattern: "{controller=Home}/{action=Index}/{id?}");

app.Run();

static string NormalizeModelStateKey(string key)
{
    if (string.IsNullOrWhiteSpace(key))
    {
        return string.Empty;
    }

    var lastSegment = key[(key.LastIndexOf('.') + 1)..];
    return lastSegment.Length == 0
        ? string.Empty
        : char.ToLowerInvariant(lastSegment[0]) + lastSegment[1..];
}

static string NormalizeContractModelStateKey(string key)
{
    if (string.IsNullOrWhiteSpace(key)) return "request";
    var path = key.Replace("$.", string.Empty, StringComparison.Ordinal).TrimStart('.');
    if (path.StartsWith("request.", StringComparison.OrdinalIgnoreCase)) path = path[8..];
    var normalized = string.Join('.', path.Split('.', StringSplitOptions.RemoveEmptyEntries).Select(segment =>
        segment.Length == 0 ? segment : char.ToLowerInvariant(segment[0]) + segment[1..]));
    return string.IsNullOrWhiteSpace(normalized) ? "request" : normalized;
}

static async Task BootstrapDeploymentAdminAsync(IServiceProvider services)
{
    var email = Environment.GetEnvironmentVariable("IRIS_BOOTSTRAP_ADMIN_EMAIL");
    var password = Environment.GetEnvironmentVariable("IRIS_BOOTSTRAP_ADMIN_PASSWORD");
    var fullName = Environment.GetEnvironmentVariable("IRIS_BOOTSTRAP_ADMIN_FULL_NAME");

    if (string.IsNullOrWhiteSpace(email) || string.IsNullOrWhiteSpace(password) || string.IsNullOrWhiteSpace(fullName))
    {
        throw new InvalidOperationException(
            "Admin bootstrap requires IRIS_BOOTSTRAP_ADMIN_EMAIL, IRIS_BOOTSTRAP_ADMIN_PASSWORD and IRIS_BOOTSTRAP_ADMIN_FULL_NAME.");
    }

    await IdentityRoleSeeder.SeedAsync(services);
    using var scope = services.CreateScope();
    var userManager = scope.ServiceProvider.GetRequiredService<UserManager<ApplicationUser>>();
    var user = await userManager.FindByEmailAsync(email);
    if (user is null)
    {
        user = new ApplicationUser
        {
            UserName = email,
            Email = email,
            EmailConfirmed = true,
            FullName = fullName,
            Department = "Reassurance",
            Position = "Administrator"
        };

        var createResult = await userManager.CreateAsync(user, password);
        if (!createResult.Succeeded)
        {
            throw new InvalidOperationException(
                $"Admin bootstrap could not create the identity account: {string.Join("; ", createResult.Errors.Select(error => error.Code))}");
        }
    }

    if (!await userManager.IsInRoleAsync(user, IdentityRoles.Admin))
    {
        var roleResult = await userManager.AddToRoleAsync(user, IdentityRoles.Admin);
        if (!roleResult.Succeeded)
        {
            throw new InvalidOperationException(
                $"Admin bootstrap could not assign the Admin role: {string.Join("; ", roleResult.Errors.Select(error => error.Code))}");
        }
    }

    Console.WriteLine("Deployment administrator is ready. Remove bootstrap credentials from the process environment.");
}
