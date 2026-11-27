using Supabase.Postgrest.Attributes;
using Supabase.Postgrest.Models;

namespace command_center.Models;

[Table("incidents")]
public class Incident : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("reporter_id")] public Guid? ReporterId { get; set; }
    [Column("type")] public string Type { get; set; } = "other";
    [Column("title")] public string Title { get; set; } = "";
    [Column("description")] public string? Description { get; set; }
    [Column("severity")] public int Severity { get; set; } = 3;
    [Column("affected_count")] public int AffectedCount { get; set; }
    [Column("has_vulnerable")] public bool HasVulnerable { get; set; }
    [Column("lat")] public double Lat { get; set; }
    [Column("lng")] public double Lng { get; set; }
    [Column("barangay")] public string? Barangay { get; set; }
    [Column("status")] public string Status { get; set; } = "reported";
    [Column("priority_score", ignoreOnInsert: true, ignoreOnUpdate: true)] public int PriorityScore { get; set; }
    [Column("priority_label", ignoreOnInsert: true, ignoreOnUpdate: true)] public string PriorityLabel { get; set; } = "low";
    [Column("verification_score", ignoreOnInsert: true, ignoreOnUpdate: true)] public int VerificationScore { get; set; }
    [Column("is_simulated", ignoreOnInsert: true, ignoreOnUpdate: true)] public bool IsSimulated { get; set; }
    [Column("created_at", ignoreOnInsert: true, ignoreOnUpdate: true)] public DateTime? CreatedAt { get; set; }
    [Column("updated_at", ignoreOnInsert: true, ignoreOnUpdate: true)] public DateTime? UpdatedAt { get; set; }
}
