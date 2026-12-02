using command_center.Models;
using static Supabase.Postgrest.Constants;

namespace command_center.Services;

public class IncidentService
{
    private readonly SupabaseService _sb;
    private readonly AuthService _auth;

    public IncidentService(SupabaseService sb, AuthService auth) { _sb = sb; _auth = auth; }

    public async Task<Incident> CreateAsync(Incident i)
    {
        i.ReporterId = _auth.UserId ?? throw new Exception("Not signed in.");
        i.Status = "reported";
        var res = await _sb.Client.From<Incident>().Insert(i);
        return res.Models.First();
    }

    public async Task<List<Incident>> GetMineAsync()
    {
        var uid = _auth.UserId?.ToString() ?? throw new Exception("Not signed in.");
        var res = await _sb.Client.From<Incident>()
            .Filter("reporter_id", Operator.Equals, uid)
            .Order("created_at", Ordering.Descending)
            .Get();
        return res.Models;
    }

    public async Task<List<Incident>> GetQueueAsync(string? type = null, string? status = null, string? priority = null, bool openOnly = true, int limit = 200)
    {
        var q = _sb.Client.From<Incident>().Select("*");
        if (!string.IsNullOrEmpty(type)) q = q.Filter("type", Operator.Equals, type);
        if (!string.IsNullOrEmpty(status)) q = q.Filter("status", Operator.Equals, status);
        else if (openOnly) q = q.Filter("status", Operator.In, IncidentStatuses.Open.ToList());
        if (!string.IsNullOrEmpty(priority)) q = q.Filter("priority_label", Operator.Equals, priority);
        var res = await q.Order("priority_score", Ordering.Descending).Limit(limit).Get();
        return res.Models;
    }

    public async Task<Incident?> GetByIdAsync(Guid id) =>
        await _sb.Client.From<Incident>().Filter("id", Operator.Equals, id.ToString()).Single();

    public async Task<List<IncidentEvent>> GetEventsAsync(Guid incidentId)
    {
        var res = await _sb.Client.From<IncidentEvent>()
            .Filter("incident_id", Operator.Equals, incidentId.ToString())
            .Order("created_at", Ordering.Ascending)
            .Get();
        return res.Models;
    }

    public Task SetStatusAsync(Guid incidentId, string status, string? note = null) =>
        _sb.RpcAsync("set_incident_status", new Dictionary<string, object>
        {
            { "p_incident", incidentId }, { "p_status", status }, { "p_note", note ?? "" }
        });

    public async Task<List<IncidentStat>> GetStatsAsync() =>
        (await _sb.Client.From<IncidentStat>().Get()).Models;

    public async Task<List<(string Label, int Points)>> ExplainPriorityAsync(Guid incidentId)
    {
        var json = await _sb.RpcAsync("explain_priority", new Dictionary<string, object> { { "p_incident", incidentId } });
        var list = new List<(string, int)>();
        if (json is { ValueKind: System.Text.Json.JsonValueKind.Array } arr)
            foreach (var e in arr.EnumerateArray())
                list.Add((e.GetProperty("label").GetString() ?? "", e.GetProperty("points").GetInt32()));
        return list;
    }
}
