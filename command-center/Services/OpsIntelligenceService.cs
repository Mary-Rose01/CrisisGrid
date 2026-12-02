using System.Text.Json;

namespace command_center.Services;

public record HotspotRow(string Barangay, string HazardType, int IncidentCount, int CriticalCount, decimal AvgSeverity, long TotalAffected, double CenterLat, double CenterLng);

public class OpsIntelligenceService
{
    private readonly SupabaseService _sb;

    public OpsIntelligenceService(SupabaseService sb) => _sb = sb;

    public async Task<List<HotspotRow>> GetHotspotsAsync(int limit = 15)
    {
        var json = await _sb.RpcAsync("get_hotspots", new Dictionary<string, object> { { "p_limit", limit } });
        var list = new List<HotspotRow>();
        if (json is { ValueKind: JsonValueKind.Array } arr)
        {
            foreach (var e in arr.EnumerateArray())
            {
                list.Add(new HotspotRow(
                    e.GetProperty("barangay").GetString() ?? "Unspecified",
                    e.GetProperty("hazard_type").GetString() ?? "other",
                    e.GetProperty("incident_count").GetInt32(),
                    e.GetProperty("critical_count").GetInt32(),
                    e.GetProperty("avg_severity").GetDecimal(),
                    e.GetProperty("total_affected").GetInt64(),
                    e.GetProperty("center_lat").GetDouble(),
                    e.GetProperty("center_lng").GetDouble()
                ));
            }
        }
        return list;
    }

    public async Task<int> RunEscalationAsync(int minutes = 15)
    {
        var json = await _sb.RpcAsync("escalate_stale_critical", new Dictionary<string, object> { { "p_minutes", minutes } });
        return json is { ValueKind: JsonValueKind.Number } n ? n.GetInt32() : 0;
    }

    public async Task<int> RunSimulationAsync(int count = 200)
    {
        var json = await _sb.RpcAsync("run_simulation", new Dictionary<string, object> { { "p_count", count } });
        return json is { ValueKind: JsonValueKind.Number } n ? n.GetInt32() : 0;
    }

    public async Task<int> ClearSimulationAsync()
    {
        var json = await _sb.RpcAsync("clear_simulation");
        return json is { ValueKind: JsonValueKind.Number } n ? n.GetInt32() : 0;
    }
}
