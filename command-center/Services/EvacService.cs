using System.Text.Json;
using command_center.Models;
using static Supabase.Postgrest.Constants;

namespace command_center.Services;

public record NearestEvacCenter(Guid CenterId, string Name, string? Barangay, int Remaining, int Capacity, bool HasMedical, decimal DistanceKm);

public class EvacService
{
    private readonly SupabaseService _sb;

    public EvacService(SupabaseService sb) => _sb = sb;

    public async Task<List<EvacCenter>> GetAllAsync() =>
        (await _sb.Client.From<EvacCenter>().Order("name", Ordering.Ascending).Get()).Models;

    public Task CheckInOutAsync(Guid centerId, int delta) =>
        _sb.RpcAsync("evac_checkin_out", new Dictionary<string, object>
        {
            { "p_center", centerId }, { "p_delta", delta }
        });

    public async Task UpdateDetailsAsync(Guid centerId, string status, string? needs)
    {
        await _sb.Client.From<EvacCenter>()
            .Filter("id", Operator.Equals, centerId.ToString())
            .Set(x => x.Status, status)
            .Set(x => x.Needs!, needs)
            .Update();
    }

    public async Task<List<NearestEvacCenter>> FindNearestOpenAsync(double lat, double lng, int limit = 5)
    {
        var json = await _sb.RpcAsync("nearest_open_evac_centers", new Dictionary<string, object>
        {
            { "p_lat", lat }, { "p_lng", lng }, { "p_limit", limit }
        });
        var list = new List<NearestEvacCenter>();
        if (json is { ValueKind: JsonValueKind.Array } arr)
        {
            foreach (var e in arr.EnumerateArray())
            {
                list.Add(new NearestEvacCenter(
                    e.GetProperty("center_id").GetGuid(),
                    e.GetProperty("name").GetString() ?? "",
                    e.TryGetProperty("barangay", out var b) && b.ValueKind == JsonValueKind.String ? b.GetString() : null,
                    e.GetProperty("remaining").GetInt32(),
                    e.GetProperty("capacity").GetInt32(),
                    e.GetProperty("has_medical").GetBoolean(),
                    e.GetProperty("distance_km").GetDecimal()
                ));
            }
        }
        return list;
    }
}
