using Supabase.Postgrest.Attributes;
using Supabase.Postgrest.Models;

namespace command_center.Models;

[Table("inventory_items")]
public class InventoryItem : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("agency_id")] public Guid AgencyId { get; set; }
    [Column("name")] public string Name { get; set; } = "";
    [Column("category")] public string Category { get; set; } = "";
    [Column("quantity")] public int Quantity { get; set; }
    [Column("unit_label")] public string UnitLabel { get; set; } = "pcs";
    [Column("low_threshold")] public int LowThreshold { get; set; } = 10;
}
