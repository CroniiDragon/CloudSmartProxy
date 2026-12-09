namespace Tests.Cloud;

// Rulează doar dacă e setat CLOUD_PROXY_URL; altfel testul e sărit (deci `dotnet test` local și hook-ul pre-push nu depind de cloud).
public sealed class CloudFactAttribute : FactAttribute
{
    public CloudFactAttribute()
    {
        if (string.IsNullOrWhiteSpace(CloudEnv.ProxyUrl))
            Skip = "Setează CLOUD_PROXY_URL (și CLOUD_BOOKAPI_URLS) ca să rulezi testele pe cloud.";
    }
}

public static class CloudEnv
{
    public static string? ProxyUrl => Environment.GetEnvironmentVariable("CLOUD_PROXY_URL")?.TrimEnd('/');

    // "http://ip:5032,http://ip:5033,http://ip:5034"
    public static string[] BookApiUrls =>
        (Environment.GetEnvironmentVariable("CLOUD_BOOKAPI_URLS") ?? "")
            .Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Select(u => u.TrimEnd('/')).ToArray();
}
