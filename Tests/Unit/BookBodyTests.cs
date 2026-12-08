using System.Text.Json.Nodes;
using Proxy.Sync.Helpers;

namespace Tests.Unit;

public class BookBodyTests
{
    [Fact]
    public void EnsureId_Json_GeneratesGuid_WhenIdMissing()
    {
        var result = BookBody.EnsureId("{\"title\":\"Ion\",\"author\":\"Rebreanu\"}", xml: false);

        var obj = JsonNode.Parse(result!)!.AsObject();
        Assert.True(Guid.TryParse(obj["id"]!.ToString(), out var id));
        Assert.NotEqual(Guid.Empty, id);
        Assert.NotNull(obj["lastChangedAt"]);
    }

    [Fact]
    public void EnsureId_Json_KeepsExistingValidId()
    {
        var existing = Guid.NewGuid();

        var result = BookBody.EnsureId($"{{\"id\":\"{existing}\",\"title\":\"Ion\"}}", xml: false);

        Assert.Equal(existing.ToString(), JsonNode.Parse(result!)!["id"]!.ToString());
    }

    [Fact]
    public void EnsureId_ReturnsNull_ForInvalidBody()
    {
        Assert.Null(BookBody.EnsureId("not json", xml: false));
        Assert.Null(BookBody.EnsureId("<broken", xml: true));
    }
}
