using Supabase.Postgrest.Attributes;
using Supabase.Postgrest.Models;

namespace command_center.Models;

[Table("profiles")]
public class Profile : BaseModel
{
    [PrimaryKey("id", true)] public Guid Id { get; set; }
    [Column("full_name")] public string? FullName { get; set; }
    [Column("role")] public string Role { get; set; } = Roles.Citizen;
    [Column("agency_id")] public Guid? AgencyId { get; set; }
    [Column("requested_role")] public string? RequestedRole { get; set; }
    [Column("requested_agency_id")] public Guid? RequestedAgencyId { get; set; }
    [Column("request_note")] public string? RequestNote { get; set; }
    [Column("approval_status")] public string ApprovalStatus { get; set; } = "none";
}
