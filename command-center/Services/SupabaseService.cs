using System.Text.Json;
using Supabase;
using Supabase.Gotrue;
using Supabase.Gotrue.Interfaces;
using Supabase.Postgrest.Exceptions;

namespace command_center.Services;

/// Singleton wrapper around Supabase.Client, initialized once.
public class SupabaseService
{
    private bool _initialized;
    public Supabase.Client Client { get; }
    public string Url { get; }
    public string AnonKey { get; }

    public SupabaseService(string url, string anonKey, IGotrueSessionPersistence<Session> sessionHandler)
    {
        Url = url;
        AnonKey = anonKey;
        Client = new Supabase.Client(url, anonKey, new SupabaseOptions
        {
            AutoRefreshToken = true,
            AutoConnectRealtime = false,
            SessionHandler = sessionHandler
        });
    }

    public async Task InitializeAsync()
    {
        if (_initialized) return;
        await Client.InitializeAsync();
        _initialized = true;
    }

    public Guid? CurrentUserId =>
        Guid.TryParse(Client.Auth.CurrentUser?.Id, out var id) ? id : null;

    /// Calls a Postgres function and returns the JSON result (null for void functions).
    public async Task<JsonElement?> RpcAsync(string fn, Dictionary<string, object>? args = null)
    {
        var res = await Client.Rpc(fn, args ?? new Dictionary<string, object>());
        if (string.IsNullOrWhiteSpace(res.Content)) return null;
        try { return JsonDocument.Parse(res.Content).RootElement.Clone(); }
        catch { return null; }
    }

    /// Extracts a readable message from Postgrest / Gotrue errors.
    public static string Err(Exception ex)
    {
        var raw = ex is PostgrestException pe && !string.IsNullOrWhiteSpace(pe.Content) ? pe.Content : ex.Message;
        try
        {
            using var doc = JsonDocument.Parse(raw);
            if (doc.RootElement.ValueKind == JsonValueKind.Object)
            {
                foreach (var n in new[] { "message", "msg", "error_description", "error" })
                    if (doc.RootElement.TryGetProperty(n, out var p) && p.ValueKind == JsonValueKind.String)
                        return p.GetString()!;
            }
        }
        catch { /* not json */ }
        return raw;
    }
}
