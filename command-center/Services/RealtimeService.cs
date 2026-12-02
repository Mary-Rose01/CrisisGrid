using Microsoft.JSInterop;

namespace command_center.Services;

/// Manages a Supabase Realtime WebSocket subscription via JS interop (realtime.js),
/// emitting debounced table-change notifications to Blazor pages.
public sealed class RealtimeService : IAsyncDisposable
{
    private readonly IJSRuntime _js;
    private readonly SupabaseService _sb;
    private IJSObjectReference? _module;
    private DotNetObjectReference<RealtimeService>? _ref;

    public string Status { get; private set; } = "connecting";
    public event Action<string>? TableChanged;
    public event Action<string>? StatusChanged;

    public RealtimeService(IJSRuntime js, SupabaseService sb)
    {
        _js = js;
        _sb = sb;
    }

    public async Task SubscribeAsync(params string[] tables)
    {
        _module ??= await _js.InvokeAsync<IJSObjectReference>("import", "./js/realtime.js");
        _ref ??= DotNetObjectReference.Create(this);
        var token = _sb.Client.Auth.CurrentSession?.AccessToken;
        Status = "connecting";
        StatusChanged?.Invoke(Status);
        await _module.InvokeVoidAsync("subscribe", _sb.Url, _sb.AnonKey, token, tables, _ref);
    }

    public async Task UnsubscribeAsync()
    {
        if (_module != null)
        {
            try { await _module.InvokeVoidAsync("unsubscribe"); } catch { }
        }
    }

    [JSInvokable]
    public void OnRealtimeChange(string table) => TableChanged?.Invoke(table);

    [JSInvokable]
    public void OnRealtimeStatus(string status)
    {
        Status = status;
        StatusChanged?.Invoke(status);
    }

    public async ValueTask DisposeAsync()
    {
        await UnsubscribeAsync();
        if (_module != null) { try { await _module.DisposeAsync(); } catch { } }
        _ref?.Dispose();
    }
}
