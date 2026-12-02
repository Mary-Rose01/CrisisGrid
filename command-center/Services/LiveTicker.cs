namespace command_center.Services;

/// 30-second fallback heartbeat (primary live updates arrive via RealtimeService WebSockets).
public sealed class LiveTicker : IDisposable
{
    private readonly Timer _timer;
    public event Action? Tick;

    public LiveTicker() => _timer = new Timer(_ => Tick?.Invoke(), null, TimeSpan.FromSeconds(30), TimeSpan.FromSeconds(30));

    public void Dispose() => _timer.Dispose();
}
