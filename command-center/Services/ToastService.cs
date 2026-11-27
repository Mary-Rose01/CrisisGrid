namespace command_center.Services;

public record ToastMessage(Guid Id, string Text, string Kind);

public class ToastService
{
    public List<ToastMessage> Items { get; } = new();
    public event Action? OnChange;

    public void Show(string text, string kind = "info")
    {
        var t = new ToastMessage(Guid.NewGuid(), text, kind);
        Items.Add(t);
        OnChange?.Invoke();
        _ = Task.Delay(6000).ContinueWith(_ => { Items.Remove(t); OnChange?.Invoke(); });
    }
}
