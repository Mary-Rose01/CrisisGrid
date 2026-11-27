namespace command_center.Shared;

/// Shared Tailwind class strings and small formatters.
public static class Ui
{
    public const string Input = "w-full rounded-md bg-slate-800 border border-slate-700 px-3 py-2 text-sm text-slate-100 placeholder-slate-500 focus:outline-none focus:border-sky-500";
    public const string Label = "block text-xs font-medium uppercase tracking-wide text-slate-400 mb-1";
    public const string BtnPrimary = "rounded-md bg-sky-600 hover:bg-sky-500 disabled:opacity-50 px-4 py-2 text-sm font-semibold text-white";
    public const string BtnGhost = "rounded-md border border-slate-600 hover:bg-slate-800 px-3 py-1.5 text-sm text-slate-200";
    public const string BtnDanger = "rounded-md bg-red-600 hover:bg-red-500 disabled:opacity-50 px-3 py-1.5 text-sm font-semibold text-white";
    public const string BtnOk = "rounded-md bg-emerald-600 hover:bg-emerald-500 disabled:opacity-50 px-3 py-1.5 text-sm font-semibold text-white";
    public const string Card = "rounded-lg bg-slate-900 border border-slate-800 p-4";
    public const string Th = "px-3 py-2 text-left text-xs font-semibold uppercase tracking-wide text-slate-400";
    public const string Td = "px-3 py-2 text-sm";

    public static string Pretty(string? s) => (s ?? "").Replace('_', ' ');

    public static string Ago(DateTime? dt)
    {
        if (dt == null) return "";
        var span = DateTime.UtcNow - dt.Value.ToUniversalTime();
        if (span.TotalMinutes < 1) return "just now";
        if (span.TotalHours < 1) return $"{(int)span.TotalMinutes}m";
        if (span.TotalDays < 1) return $"{(int)span.TotalHours}h";
        return $"{(int)span.TotalDays}d";
    }

    public static string When(DateTime? dt) => dt?.ToLocalTime().ToString("MMM d, HH:mm:ss") ?? "";
}
