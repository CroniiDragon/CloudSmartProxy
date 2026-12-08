using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Logging.Abstractions;
using Proxy.Sync.Cache;
using Proxy.Sync.Resilience;
using Proxy.Sync.Services;

namespace Tests.Unit;

public class ProxyHelpersTests
{
    [Fact]
    public void CircuitBreaker_Opens_AfterThreeFailures()
    {
        var breakers = new CircuitBreakerRegistry(NullLogger<CircuitBreakerRegistry>.Instance);

        Assert.True(breakers.AllowRequest("bookapi1"));
        for (var i = 0; i < 3; i++) breakers.RecordFailure("bookapi1");

        Assert.False(breakers.AllowRequest("bookapi1"));
        Assert.True(breakers.AllowRequest("bookapi2")); // alte instanțe nu sunt afectate
    }

    [Fact]
    public void CircuitBreaker_Closes_AfterSuccess()
    {
        var breakers = new CircuitBreakerRegistry(NullLogger<CircuitBreakerRegistry>.Instance);
        for (var i = 0; i < 3; i++) breakers.RecordFailure("bookapi1");

        breakers.RecordSuccess("bookapi1");

        Assert.True(breakers.AllowRequest("bookapi1"));
    }

    [Fact]
    public void CacheKey_DependsOnFormat_AndIgnoresTrailingSlashAndCase()
    {
        var json = RedisBookCache.KeyFor(new PathString("/api/Book/"), QueryString.Empty, "json");
        var xml = RedisBookCache.KeyFor(new PathString("/api/book"), QueryString.Empty, "xml");

        Assert.Equal("books:json:/api/book", json);
        Assert.NotEqual(json, xml);
    }

    [Fact]
    public void ParseInstances_ParsesIdsAndUrls()
    {
        var list = InstanceRegistry.ParseInstances("bookapi1=http://a:8080, bookapi2=https://b.example.com/");

        Assert.Equal(2, list.Count);
        Assert.Equal("bookapi1", list[0].Id);
        Assert.Equal("http://a:8080/", list[0].Uri.ToString());
        Assert.Equal("https://b.example.com/", list[1].Uri.ToString());
    }

    [Fact]
    public void ParseInstances_Throws_OnInvalidFormat()
    {
        Assert.Throws<FormatException>(() => InstanceRegistry.ParseInstances("http://no-id"));
    }
}
