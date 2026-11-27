namespace command_center.Services;

/// 5-second polling heartbeat (the plan's realtime fallback). Pages subscribe and re-query on Tick.
public sealed class LiveTicker : IDisposable
{
    private readonly Timer _timer;
    public event Action? Tick;

    public LiveTicker() => _timer = new Timer(_ => Tick?.Invoke(), null, TimeSpan.FromSeconds(5), TimeSpan.FromSeconds(5));

    public void Dispose() => _timer.Dispose();
}
