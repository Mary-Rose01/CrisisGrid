namespace command_center.Services;

/// Lightweight English / Filipino (Tagalog) localization for citizen & public-facing flows.
public sealed class LocalizationService
{
    public string Language { get; private set; } = "en";
    public event Action? OnChanged;

    public void Toggle()
    {
        Language = Language == "en" ? "fil" : "en";
        OnChanged?.Invoke();
    }

    public string T(string key) =>
        (Language == "fil" && Fil.TryGetValue(key, out var f)) ? f
        : En.TryGetValue(key, out var e) ? e
        : key;

    private static readonly Dictionary<string, string> En = new()
    {
        ["report.heading"] = "Report an incident",
        ["report.submitted"] = "Report submitted. Thank you.",
        ["report.priority"] = "Computed priority:",
        ["report.another"] = "Submit another",
        ["report.my_reports"] = "My reports",
        ["report.type"] = "Type",
        ["report.title"] = "Title",
        ["report.description"] = "Description",
        ["report.severity"] = "Severity",
        ["report.affected"] = "People affected",
        ["report.vulnerable"] = "Vulnerable people present (children, elderly, disabled)",
        ["report.barangay"] = "Barangay",
        ["report.location"] = "Location",
        ["report.submit"] = "Submit report",
        ["report.submitting"] = "Submitting…",
        ["public.banner"] = "Public advisory view: verified, active incidents and evacuation centers only.",
        ["public.login"] = "Staff login",
        ["public.live"] = "Live",
        ["public.syncing"] = "Syncing",
    };

    private static readonly Dictionary<string, string> Fil = new()
    {
        ["report.heading"] = "Mag-ulat ng insidente",
        ["report.submitted"] = "Naipadala na ang ulat. Salamat.",
        ["report.priority"] = "Nalkalkulang priyoridad:",
        ["report.another"] = "Mag-ulat muli",
        ["report.my_reports"] = "Mga ulat ko",
        ["report.type"] = "Uri ng sakuna",
        ["report.title"] = "Pamagat",
        ["report.description"] = "Detalye",
        ["report.severity"] = "Tindi",
        ["report.affected"] = "Bilang ng apektado",
        ["report.vulnerable"] = "May mga nangangailangan ng tulong (bata, matanda, PWD)",
        ["report.barangay"] = "Barangay",
        ["report.location"] = "Lokasyon",
        ["report.submit"] = "Ipadala ang ulat",
        ["report.submitting"] = "Ipinapadala…",
        ["public.banner"] = "Pampublikong abiso: beripikadong aktibong insidente at mga evacuation center lamang.",
        ["public.login"] = "Staff login",
        ["public.live"] = "Live",
        ["public.syncing"] = "Kumokonekta",
    };
}
