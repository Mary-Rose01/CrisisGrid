using Supabase.Postgrest.Attributes;
using Supabase.Postgrest.Models;

namespace command_center.Models;

[Table("messages")]
public class Message : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("incident_id")] public Guid? IncidentId { get; set; }
    [Column("sender_id")] public Guid SenderId { get; set; }
    [Column("body")] public string Body { get; set; } = "";
    [Column("is_announcement")] public bool IsAnnouncement { get; set; }
    [Column("created_at", ignoreOnInsert: true, ignoreOnUpdate: true)] public DateTime? CreatedAt { get; set; }
}
