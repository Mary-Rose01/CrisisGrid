using Supabase.Postgrest.Attributes;
using Supabase.Postgrest.Models;

namespace command_center.Models;

[Table("incident_events")]
public class IncidentEvent : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("incident_id")] public Guid IncidentId { get; set; }
    [Column("actor_id")] public Guid? ActorId { get; set; }
    [Column("event")] public string Event { get; set; } = "";
    [Column("note")] public string? Note { get; set; }
    [Column("created_at", ignoreOnInsert: true, ignoreOnUpdate: true)] public DateTime? CreatedAt { get; set; }
}
