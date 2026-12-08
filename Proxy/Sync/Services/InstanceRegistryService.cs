using Consul;
using Proxy.Sync.Models;
using System.Collections.Concurrent;

namespace Proxy.Sync.Services
{
    public class InstanceRegistry
    {
        private readonly ConcurrentDictionary<string, BookInstance> _known = new();
        private readonly ConcurrentDictionary<string, SemaphoreSlim> _locks = new();
        private readonly IConsulClient? _consul;
        private readonly ILogger<InstanceRegistry> _logger;
        private readonly IReadOnlyList<(string Id, Uri Uri)> _static = [];
        private static readonly HttpClient HealthClient = new() { Timeout = TimeSpan.FromSeconds(2) };
        private const string ServiceName = "bookapi";

        public InstanceRegistry(IConfiguration config, ILogger<InstanceRegistry> logger)
        {
            _logger = logger;

            // Mod cloud: listă statică "id=url,id=url" (ex. BookApi__Instances). Dacă lipsește, folosim Consul.
            var list = config["BookApi:Instances"];
            if (!string.IsNullOrWhiteSpace(list))
            {
                _static = ParseInstances(list);
                foreach (var (id, uri) in _static)
                    _known[id] = new BookInstance(id, uri, false);
                _logger.LogInformation("Descoperire statică: {Count} instanțe BookAPI", _static.Count);
            }
            else
            {
                var address = config["Consul:Address"] ?? "http://consul:8500";
                _consul = new ConsulClient(c => c.Address = new Uri(address));
            }
        }

        // "bookapi1=https://host1,bookapi2=https://host2" -> [(bookapi1, uri), ...]
        public static IReadOnlyList<(string Id, Uri Uri)> ParseInstances(string value) =>
            value.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
                 .Select(part =>
                 {
                     var i = part.IndexOf('=');
                     if (i <= 0) throw new FormatException($"Instanță invalidă '{part}', format așteptat id=url");
                     return (part[..i].Trim(), new Uri(part[(i + 1)..].Trim().TrimEnd('/') + "/"));
                 })
                 .ToList();

        // Toate instanțele văzute vreodată, ordonate după Id (ordine fixă pentru lock-uri)
        public IReadOnlyList<BookInstance> Instances => _known.Values.OrderBy(i => i.Id).ToList();

        public SemaphoreSlim LockFor(string id) => _locks.GetOrAdd(id, _ => new SemaphoreSlim(1, 1));

        public async Task RefreshAsync(CancellationToken ct)
        {
            if (_consul is null)
            {
                await RefreshStaticAsync(ct);
                return;
            }

            try
            {
                // passingOnly = false: vrem și instanțele critice, ca să le putem ține în evidență
                var result = await _consul.Health.Service(ServiceName, "", false, ct);
                var seen = new HashSet<string>();

                foreach (var entry in result.Response)
                {
                    var healthy = entry.Checks.All(c => c.Status.Status == "passing");
                    var uri = new Uri($"http://{entry.Service.Address}:{entry.Service.Port}");
                    _known[entry.Service.ID] = new BookInstance(entry.Service.ID, uri, healthy);
                    seen.Add(entry.Service.ID);
                }

                // Instanțe șterse din Consul (după DeregisterCriticalServiceAfter): le păstrăm, dar nesănătoase
                foreach (var kv in _known)
                {
                    if (!seen.Contains(kv.Key) && kv.Value.Healthy)
                        _known[kv.Key] = kv.Value with { Healthy = false };
                }
            }
            catch (Exception ex)
            {
                _logger.LogWarning("Consul indisponibil la refresh: {Message}", ex.Message);
            }
        }

        // Mod static: health-check HTTP pe /health la fiecare instanță
        private async Task RefreshStaticAsync(CancellationToken ct)
        {
            await Task.WhenAll(_static.Select(async x =>
            {
                bool healthy;
                try
                {
                    using var r = await HealthClient.GetAsync(new Uri(x.Uri, "health"), ct);
                    healthy = r.IsSuccessStatusCode;
                }
                catch (Exception) when (!ct.IsCancellationRequested) { healthy = false; }

                _known[x.Id] = new BookInstance(x.Id, x.Uri, healthy);
            }));
        }
    }
}
