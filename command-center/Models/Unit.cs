using Supabase.Postgrest.Attributes;
using Supabase.Postgrest.Models;

namespace command_center.Models;

[Table("units")]
public class Unit : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("agency_id")] public Guid AgencyId { get; set; }
    [Column("responder_id")] public Guid? ResponderId { get; set; }
    [Column("name")] public string Name { get; set; } = "";
    [Column("capability")] public List<string> Capability { get; set; } = new();
    [Column("status")] public string Status { get; set; } = "available";
    [Column("lat")] public double Lat { get; set; }
    [Column("lng")] public double Lng { get; set; }
    [Column("updated_at", ignoreOnInsert: true, ignoreOnUpdate: true)] public DateTime? UpdatedAt { get; set; }
}
