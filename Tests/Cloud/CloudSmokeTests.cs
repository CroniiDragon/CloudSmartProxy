using System.Net;
using System.Net.Http.Json;
using System.Text.Json;

namespace Tests.Cloud;

// Teste pe aplicația deployată în cloud (proxy + instanțele BookAPI), prin HTTP real.
public class CloudSmokeTests
{
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(15) };
    private static string Proxy => CloudEnv.ProxyUrl!;

    private static object NewBook(Guid id, string title) =>
        new { id, title, author = "Test Cloud", publishedYear = 2026, pages = 1, genre = "test" };

    [CloudFact]
    public async Task Proxy_ReturnsBookList()
    {
        var response = await Http.GetAsync($"{Proxy}/api/book");

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        var books = await response.Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(JsonValueKind.Array, books.ValueKind);
    }

    [CloudFact]
    public async Task EveryBookApiInstance_IsHealthy()
    {
        Assert.NotEmpty(CloudEnv.BookApiUrls);

        foreach (var url in CloudEnv.BookApiUrls)
        {
            var response = await Http.GetAsync($"{url}/health");
            Assert.True(response.IsSuccessStatusCode, $"{url}/health a răspuns {(int)response.StatusCode}");
        }
    }

    [CloudFact]
    public async Task Write_ThroughProxy_IsReplicatedToAllInstances_ThenDeleted()
    {
        var id = Guid.NewGuid();

        var put = await Http.PutAsJsonAsync($"{Proxy}/api/book", NewBook(id, "Replicare cloud"));
        Assert.Equal(HttpStatusCode.OK, put.StatusCode);

        foreach (var url in CloudEnv.BookApiUrls)
        {
            var found = await Http.GetAsync($"{url}/api/book/{id}");
            Assert.Equal(HttpStatusCode.OK, found.StatusCode);
        }

        var delete = await Http.DeleteAsync($"{Proxy}/api/book/{id}");
        Assert.Equal(HttpStatusCode.NoContent, delete.StatusCode);

        foreach (var url in CloudEnv.BookApiUrls)
        {
            var gone = await Http.GetAsync($"{url}/api/book/{id}");
            Assert.NotEqual(HttpStatusCode.OK, gone.StatusCode); // 204: nu mai există
        }
    }

    [CloudFact]
    public async Task Proxy_CachesGetResponses_AfterAWrite()
    {
        var id = Guid.NewGuid();
        await Http.PutAsJsonAsync($"{Proxy}/api/book", NewBook(id, "Test cache")); // scrierea golește cache-ul

        var first = await Http.GetAsync($"{Proxy}/api/book?cachetest={id}");
        var second = await Http.GetAsync($"{Proxy}/api/book?cachetest={id}");

        Assert.Equal("MISS", first.Headers.GetValues("X-Cache").Single());
        Assert.Equal("HIT", second.Headers.GetValues("X-Cache").Single());
        Assert.True(first.Headers.Contains("X-Served-By")); // ce instanță a răspuns

        await Http.DeleteAsync($"{Proxy}/api/book/{id}");
    }

    [CloudFact]
    public async Task Proxy_ReturnsXml_WhenAcceptHeaderAsksForIt()
    {
        using var request = new HttpRequestMessage(HttpMethod.Get, $"{Proxy}/api/book?xmltest={Guid.NewGuid()}");
        request.Headers.TryAddWithoutValidation("Accept", "application/xml");

        var response = await Http.SendAsync(request);
        var body = await response.Content.ReadAsStringAsync();

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Contains("xml", response.Content.Headers.ContentType?.MediaType ?? "");
        Assert.StartsWith("<", body.TrimStart());
    }
}
