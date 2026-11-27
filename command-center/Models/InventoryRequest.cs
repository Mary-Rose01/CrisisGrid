using Supabase.Postgrest.Attributes;
using Supabase.Postgrest.Models;

namespace command_center.Models;

[Table("inventory_requests")]
public class InventoryRequest : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("item_name")] public string ItemName { get; set; } = "";
    [Column("qty")] public int Qty { get; set; }
    [Column("from_agency_id")] public Guid FromAgencyId { get; set; }
    [Column("to_agency_id")] public Guid ToAgencyId { get; set; }
    [Column("status")] public string Status { get; set; } = "pending";
    [Column("requested_by")] public Guid? RequestedBy { get; set; }
}
