using Microsoft.JSInterop;
using System.Text.Json;
using Supabase.Gotrue;
using Supabase.Gotrue.Interfaces;

namespace command_center.Services;

/// Persists the Supabase session in browser localStorage (WASM runs in-process, so sync JS interop is fine).
public class LocalStorageSessionHandler : IGotrueSessionPersistence<Session>
{
    private const string Key = "crisisgrid.session";
    private readonly IJSInProcessRuntime _js;

    public LocalStorageSessionHandler(IJSInProcessRuntime js) => _js = js;

    public void SaveSession(Session session) =>
        _js.InvokeVoid("localStorage.setItem", Key, JsonSerializer.Serialize(session));

    public void DestroySession() => _js.InvokeVoid("localStorage.removeItem", Key);

    public Session? LoadSession()
    {
        var json = _js.Invoke<string?>("localStorage.getItem", Key);
        if (string.IsNullOrWhiteSpace(json)) return null;
        try { return JsonSerializer.Deserialize<Session>(json); }
        catch { return null; }
    }
}
