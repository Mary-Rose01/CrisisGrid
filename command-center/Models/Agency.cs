using Supabase.Postgrest.Attributes;
using Supabase.Postgrest.Models;

namespace command_center.Models;

[Table("agencies")]
public class Agency : BaseModel
{
    [PrimaryKey("id", false)] public Guid Id { get; set; }
    [Column("name")] public string Name { get; set; } = "";
    [Column("kind")] public string Kind { get; set; } = "government";
}
