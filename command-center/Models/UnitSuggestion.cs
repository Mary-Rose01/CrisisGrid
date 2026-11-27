namespace command_center.Models;

// Result row of rpc suggest_units (parsed manually, not a table model).
public class UnitSuggestion
{
    public Guid UnitId { get; set; }
    public string UnitName { get; set; } = "";
    public string AgencyName { get; set; } = "";
    public decimal DistanceKm { get; set; }
    public bool CapabilityMatch { get; set; }
}
