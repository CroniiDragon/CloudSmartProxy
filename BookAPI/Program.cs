using BookAPI.Repositories;
using BookAPI.ServiceDiscovery;
using BookAPI.Settings;
using Common.Models;
using Consul;
using Microsoft.Extensions.Options;

var builder = WebApplication.CreateBuilder(args);

builder.Services.AddControllers();

builder.Services.Configure<MongoDbSettings>(builder.Configuration.GetSection("MongoDbSettings"));
builder.Services.AddSingleton<IMongoDbSettings>(provider => provider.GetRequiredService<IOptions<MongoDbSettings>>().Value);

builder.Services.AddScoped<IMongoRepository<Book>, MongoRepository<Book>>();

// Health check: ping la MongoDB
builder.Services.AddSingleton<MongoHealthCheck>();
builder.Services.AddHealthChecks().AddCheck<MongoHealthCheck>("mongodb");

// Înregistrare în Consul (doar dacă e configurat; în cloud se folosește lista statică din proxy)
if (!string.IsNullOrWhiteSpace(builder.Configuration["ServiceDiscovery:ConsulAddress"]))
{
    builder.Services.AddSingleton<IConsulClient>(_ => new ConsulClient(cfg =>
    {
        cfg.Address = new Uri(builder.Configuration["ServiceDiscovery:ConsulAddress"]!);
    }));
    builder.Services.AddHostedService<ConsulRegistrationService>();
}

builder.Services.AddControllers().AddXmlSerializerFormatters();

builder.Services.AddOpenApi();

var app = builder.Build();

if (app.Environment.IsDevelopment())
{
    app.MapOpenApi();
}

app.UseAuthorization();

app.MapControllers();
app.MapHealthChecks("/health");

// Endpoint de salut: arata si ce instanta a raspuns (hostname-ul containerului).
app.MapGet("/hi", () => Results.Text(
    $"Salut din BookAPI! Instanta: {Environment.MachineName}\n" +
    "Fapt: primul 'bug' informatic a fost un molie real, prins in 1947 intr-un calculator Harvard Mark II.\n" +
    $"Ora serverului (UTC): {DateTime.UtcNow:O}\n"));

app.Run();