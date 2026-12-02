using command_center.Models;
using static Supabase.Postgrest.Constants;

namespace command_center.Services;

public class InventoryService
{
    private readonly SupabaseService _sb;
    private readonly AuthService _auth;

    public InventoryService(SupabaseService sb, AuthService auth)
    {
        _sb = sb;
        _auth = auth;
    }

    public async Task<List<InventoryItem>> GetItemsAsync(Guid? agencyId = null)
    {
        var q = _sb.Client.From<InventoryItem>().Select("*");
        if (agencyId.HasValue) q = q.Filter("agency_id", Operator.Equals, agencyId.Value.ToString());
        return (await q.Order("name", Ordering.Ascending).Get()).Models;
    }

    public Task AdjustQuantityAsync(Guid itemId, int delta) =>
        _sb.RpcAsync("adjust_inventory", new Dictionary<string, object>
        {
            { "p_item", itemId }, { "p_delta", delta }
        });

    public async Task AddItemAsync(InventoryItem item)
    {
        await _sb.Client.From<InventoryItem>().Insert(item);
    }

    public async Task<List<InventoryRequest>> GetRequestsAsync() =>
        (await _sb.Client.From<InventoryRequest>().Order("created_at", Ordering.Descending).Limit(50).Get()).Models;

    public async Task CreateRequestAsync(string itemName, int qty, Guid fromAgencyId, Guid toAgencyId)
    {
        var uid = _auth.UserId ?? throw new Exception("Not signed in.");
        await _sb.Client.From<InventoryRequest>().Insert(new InventoryRequest
        {
            ItemName = itemName,
            Qty = qty,
            FromAgencyId = fromAgencyId,
            ToAgencyId = toAgencyId,
            Status = "pending",
            RequestedBy = uid
        });
    }

    public Task ResolveRequestAsync(Guid requestId, string decision) =>
        _sb.RpcAsync("resolve_inventory_request", new Dictionary<string, object>
        {
            { "p_request", requestId }, { "p_decision", decision }
        });
}
