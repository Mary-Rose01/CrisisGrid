namespace command_center.Shared;

/// Shared CrisisGrid design tokens, Tailwind utility presets, and small formatters.
public static class Ui
{
    // Form controls
    public const string Input = "w-full min-h-[2.45rem] rounded-[9px] bg-[#0D0818] border border-[#493454] px-3 py-2 text-sm text-[#F8F5FF] placeholder-[#92899F]/70 transition-colors focus:outline-none focus:border-[#48C8ED] focus:ring-1 focus:ring-[#48C8ED]/40";
    public const string Select = "w-full min-h-[2.45rem] rounded-[9px] bg-[#1A112A] border border-[#493454] px-3 py-2 text-sm text-[#F8F5FF] transition-colors focus:outline-none focus:border-[#48C8ED] focus:ring-1 focus:ring-[#48C8ED]/40";
    public const string Label = "block font-mono text-[10px] font-semibold uppercase tracking-[0.12em] text-[#B4AABD] mb-1.5";

    // Buttons
    public const string BtnPrimary = "inline-flex items-center justify-center gap-1.5 cursor-pointer transition-all rounded-[9px] bg-[#F31B82] hover:bg-[#ff3293] active:scale-[0.99] disabled:opacity-45 disabled:cursor-not-allowed px-3.5 py-2 text-xs font-extrabold tracking-wide text-[#170817] border border-[#F31B82] shadow-sm shadow-[#F31B82]/20";
    public const string BtnCyan = "inline-flex items-center justify-center gap-1.5 cursor-pointer transition-all rounded-[9px] bg-[#48C8ED] hover:bg-[#66d4f4] active:scale-[0.99] disabled:opacity-45 disabled:cursor-not-allowed px-3.5 py-2 text-xs font-extrabold tracking-wide text-[#08131C] border border-[#48C8ED]";
    public const string BtnGhost = "inline-flex items-center justify-center gap-1.5 cursor-pointer transition-colors rounded-[9px] border border-[#493454] bg-[#21152E] hover:bg-[#2C1C3D] hover:border-[#65467A] disabled:opacity-45 disabled:cursor-not-allowed px-3 py-1.5 text-xs font-semibold text-[#F8F5FF]";
    public const string BtnSmall = "inline-flex items-center justify-center gap-1 cursor-pointer transition-colors rounded-[7px] border border-[#46344F] bg-[#21152E] hover:bg-[#2E1E40] hover:border-[#65467A] disabled:opacity-45 disabled:cursor-not-allowed px-2.5 py-1 text-[11px] font-semibold text-[#F8F5FF]";
    public const string BtnDanger = "inline-flex items-center justify-center gap-1.5 cursor-pointer transition-colors rounded-[9px] bg-[#3A1527] hover:bg-[#F04450] border border-[#F04450]/70 hover:border-[#F04450] disabled:opacity-45 disabled:cursor-not-allowed px-3 py-1.5 text-xs font-bold text-[#FF8C94] hover:text-white";
    public const string BtnOk = "inline-flex items-center justify-center gap-1.5 cursor-pointer transition-colors rounded-[9px] bg-[#102B25] hover:bg-[#4BD6A0] border border-[#4BD6A0]/60 hover:border-[#4BD6A0] disabled:opacity-45 disabled:cursor-not-allowed px-3 py-1.5 text-xs font-bold text-[#4BD6A0] hover:text-[#071913]";

    // Surfaces & panels
    public const string Card = "cg-panel p-4 md:p-5";
    public const string CardFlat = "rounded-[12px] bg-[#171027] border border-[#30243F] p-4";
    public const string Panel = "cg-panel overflow-hidden";
    public const string PanelHead = "cg-panel-head";
    public const string PanelBody = "cg-panel-body";

    // Table cells
    public const string Th = "px-3.5 py-2.5 text-left font-mono text-[10px] font-semibold uppercase tracking-[0.12em] text-[#92899F] bg-[#100B1C]";
    public const string Td = "px-3.5 py-3 text-xs md:text-sm text-[#F8F5FF]";

    // Alerts
    public const string AlertErr = "rounded-[10px] border border-[#F04450]/50 bg-[#3A1527]/70 px-3.5 py-2.5 text-xs md:text-sm text-[#FF9AA1]";
    public const string AlertWarn = "rounded-[10px] border border-[#FFE14A]/40 bg-[#332714]/70 px-3.5 py-2.5 text-xs md:text-sm text-[#FFE14A]";
    public const string AlertOk = "rounded-[10px] border border-[#4BD6A0]/45 bg-[#102B25]/70 px-3.5 py-2.5 text-xs md:text-sm text-[#4BD6A0]";

    public static string Pretty(string? s) => (s ?? "").Replace('_', ' ');

    /// Replaces underscores with spaces and capitalizes the first character (e.g. "en_route" -> "En route", "flood" -> "Flood").
    public static string Title(string? s)
    {
        var p = Pretty(s).Trim();
        return p.Length == 0 ? "" : char.ToUpperInvariant(p[0]) + p[1..];
    }

    public static string Initials(string? nameOrEmail)
    {
        if (string.IsNullOrWhiteSpace(nameOrEmail)) return "CG";
        var parts = nameOrEmail.Trim().Split(new[] { ' ', '@', '.', '_' }, StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length >= 2) return $"{char.ToUpperInvariant(parts[0][0])}{char.ToUpperInvariant(parts[1][0])}";
        var s = parts[0];
        return s.Length >= 2 ? s[..2].ToUpperInvariant() : s.ToUpperInvariant();
    }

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
