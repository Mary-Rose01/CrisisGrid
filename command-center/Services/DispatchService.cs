using System.Text.Json;
using command_center.Models;
using static Supabase.Postgrest.Constants;

namespace command_center.Services;

public class DispatchService
{
    private readonly SupabaseService _sb;
    private readonly AuthService _auth;

    public DispatchService(SupabaseService sb, AuthService auth) { _sb = sb; _auth = auth; }

    public async Task<List<UnitSuggestion>> SuggestAsync(Guid incidentId, int limit = 5)
    {
        var json = await _sb.RpcAsync("suggest_units", new Dictionary<string, object>
        {
            { "p_incident", incidentId }, { "p_limit", limit }
        });
        var list = new List<UnitSuggestion>();
        if (json is { ValueKind: JsonValueKind.Array } arr)
            foreach (var e in arr.EnumerateArray())
                list.Add(new UnitSuggestion
                {
                    UnitId = e.GetProperty("unit_id").GetGuid(),
                    UnitName = e.GetProperty("unit_name").GetString() ?? "",
                    AgencyName = e.GetProperty("agency_name").GetString() ?? "",
                    DistanceKm = e.GetProperty("distance_km").GetDecimal(),
                    CapabilityMatch = e.GetProperty("capability_match").GetBoolean()
                });
        return list;
    }

    public Task ConfirmAsync(Guid incidentId, Guid unitId) =>
        _sb.RpcAsync("confirm_dispatch", new Dictionary<string, object>
        {
            { "p_incident", incidentId }, { "p_unit", unitId }
        });

    public Task AdvanceAsync(Guid dispatchId, string status) =>
        _sb.RpcAsync("advance_dispatch", new Dictionary<string, object>
        {
            { "p_dispatch", dispatchId }, { "p_status", status }
        });

    public async Task<List<Dispatch>> GetForIncidentAsync(Guid incidentId) =>
        (await _sb.Client.From<Dispatch>()
            .Filter("incident_id", Operator.Equals, incidentId.ToString())
            .Order("created_at", Ordering.Descending).Get()).Models;

    public async Task<List<Dispatch>> GetActiveAsync() =>
        (await _sb.Client.From<Dispatch>()
            .Filter("status", Operator.In, DispatchStatuses.Active.ToList()).Get()).Models;

    public async Task<List<Unit>> GetUnitsAsync(string? status = null)
    {
        var q = _sb.Client.From<Unit>().Select("*");
        if (!string.IsNullOrEmpty(status)) q = q.Filter("status", Operator.Equals, status);
        return (await q.Order("name", Ordering.Ascending).Get()).Models;
    }

    public async Task<List<Agency>> GetAgenciesAsync() =>
        (await _sb.Client.From<Agency>().Order("name", Ordering.Ascending).Get()).Models;

    public async Task<List<Profile>> GetResponderProfilesAsync() =>
        (await _sb.Client.From<Profile>().Filter("role", Operator.Equals, Roles.Responder).Get()).Models;

    public async Task SaveUnitAsync(Unit u)
    {
        if (u.Id == Guid.Empty)
        {
            await _sb.Client.From<Unit>().Insert(u);
            return;
        }
        await _sb.Client.From<Unit>().Filter("id", Operator.Equals, u.Id.ToString())
            .Set(x => x.Name, u.Name)
            .Set(x => x.AgencyId, u.AgencyId)
            .Set(x => x.Capability, u.Capability)
            .Set(x => x.Lat, u.Lat)
            .Set(x => x.Lng, u.Lng)
            .Set(x => x.ResponderId!, u.ResponderId)
            .Update();
    }

    /// The unit linked to the signed-in responder (units.responder_id = auth.uid()).
    public async Task<Unit?> GetMyUnitAsync()
    {
        var uid = _auth.UserId?.ToString() ?? throw new Exception("Not signed in.");
        return await _sb.Client.From<Unit>().Filter("responder_id", Operator.Equals, uid).Single();
    }

    public async Task<Dispatch?> GetMyDispatchAsync()
    {
        var unit = await GetMyUnitAsync();
        if (unit == null) return null;
        var res = await _sb.Client.From<Dispatch>()
            .Filter("unit_id", Operator.Equals, unit.Id.ToString())
            .Filter("status", Operator.In, DispatchStatuses.Active.ToList())
            .Order("created_at", Ordering.Descending).Limit(1).Get();
        return res.Models.FirstOrDefault();
    }

    public Task UpdateMyLocationAsync(double lat, double lng) =>
        _sb.RpcAsync("update_my_unit_location", new Dictionary<string, object>
        {
            { "p_lat", lat }, { "p_lng", lng }
        });
}
