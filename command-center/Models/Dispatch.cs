using Supabase.Postgrest.Attributes;
using Supabase.Postgrest.Models;

namespace command_center.Models;

[Table("dispatches")]
public class Dispatch : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("incident_id")] public Guid IncidentId { get; set; }
    [Column("unit_id")] public Guid UnitId { get; set; }
    [Column("status")] public string Status { get; set; } = "suggested";
    [Column("dispatched_by")] public Guid? DispatchedBy { get; set; }
    [Column("created_at", ignoreOnInsert: true, ignoreOnUpdate: true)] public DateTime? CreatedAt { get; set; }
    [Column("updated_at", ignoreOnInsert: true, ignoreOnUpdate: true)] public DateTime? UpdatedAt { get; set; }
}
