using Supabase.Postgrest.Attributes;
using Supabase.Postgrest.Models;

namespace command_center.Models;

/// Read-only view public_incidents (no reporter data).
[Table("public_incidents")]
public class PublicIncident : BaseModel
{
    [Column("id")] public Guid Id { get; set; }
    [Column("type")] public string Type { get; set; } = "";
    [Column("title")] public string Title { get; set; } = "";
    [Column("severity")] public int Severity { get; set; }
    [Column("lat")] public double Lat { get; set; }
    [Column("lng")] public double Lng { get; set; }
    [Column("status")] public string Status { get; set; } = "";
    [Column("priority_label")] public string PriorityLabel { get; set; } = "low";
}
