using Supabase.Postgrest.Attributes;
using Supabase.Postgrest.Models;

namespace command_center.Models;

[Table("evac_centers")]
public class EvacCenter : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("name")] public string Name { get; set; } = "";
    [Column("barangay")] public string? Barangay { get; set; }
    [Column("lat")] public double Lat { get; set; }
    [Column("lng")] public double Lng { get; set; }
    [Column("capacity")] public int Capacity { get; set; }
    [Column("occupancy")] public int Occupancy { get; set; }
    [Column("status")] public string Status { get; set; } = "open";
    [Column("has_medical")] public bool HasMedical { get; set; }
    [Column("needs")] public string? Needs { get; set; }
    [Column("manager_id")] public Guid? ManagerId { get; set; }
}
