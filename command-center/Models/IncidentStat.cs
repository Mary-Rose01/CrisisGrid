using Supabase.Postgrest.Attributes;
using Supabase.Postgrest.Models;

namespace command_center.Models;

[Table("incident_stats")]
public class IncidentStat : BaseModel
{
    [Column("priority_label")] public string PriorityLabel { get; set; } = "";
    [Column("status")] public string Status { get; set; } = "";
    [Column("total")] public int Total { get; set; }
}
