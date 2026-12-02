using System.Text.Json;
using command_center.Models;
using Microsoft.JSInterop;
using static Supabase.Postgrest.Constants;

namespace command_center.Services;

/// Loads map data, pushes JSON to Leaflet (map.js), and only re-pushes a layer when its data changed.
public class MapService : IAsyncDisposable
{
    private readonly IJSRuntime _js;
    private readonly SupabaseService _sb;
    private readonly IncidentService _incidents;
    private readonly DispatchService _dispatch;
    private readonly ToastService _toast;
    private IJSObjectReference? _module;
    private string? _lastInc, _lastUnits, _lastEvac, _lastLines;
    private Dictionary<Guid, string>? _agencyCache;
    private readonly HashSet<Guid> _seen = new();
    private bool _firstLoad = true;

    public List<Incident> Incidents { get; private set; } = new();
    public List<EvacCenter> EvacCenters { get; private set; } = new();

    public MapService(IJSRuntime js, SupabaseService sb, IncidentService incidents, DispatchService dispatch, ToastService toast)
    {
        _js = js; _sb = sb; _incidents = incidents; _dispatch = dispatch; _toast = toast;
    }

    public async Task InitAsync(string elementId, object dotNetRef, bool allowDetails, double lat = 10.3157, double lng = 123.8854, int zoom = 12)
    {
        _module ??= await _js.InvokeAsync<IJSObjectReference>("import", "./js/map.js");
        _lastInc = _lastUnits = _lastEvac = _lastLines = null;
        _seen.Clear();
        _firstLoad = true;
        await _module.InvokeVoidAsync("initMap", elementId, lat, lng, zoom, dotNetRef, allowDetails);
    }

    public async Task DestroyAsync()
    {
        if (_module != null) await _module.InvokeVoidAsync("destroyMap");
    }

    public ValueTask SetLayerVisibleAsync(string layer, bool visible) =>
        _module?.InvokeVoidAsync("setLayerVisible", layer, visible) ?? ValueTask.CompletedTask;

    public ValueTask FlyToAsync(double lat, double lng) =>
        _module?.InvokeVoidAsync("flyTo", lat, lng, 15) ?? ValueTask.CompletedTask;

    public ValueTask OpenPopupAsync(Guid id) =>
        _module?.InvokeVoidAsync("openPopup", id.ToString()) ?? ValueTask.CompletedTask;

    public ValueTask PulseAsync(Guid id) =>
        _module?.InvokeVoidAsync("pulseMarker", id.ToString()) ?? ValueTask.CompletedTask;

    private static string ToJson(object o) => JsonSerializer.Serialize(o);

    private async Task PushIfChanged(string fn, string json, Action<string> remember, string? last)
    {
        if (json == last || _module == null) return;
        remember(json);
        await _module.InvokeVoidAsync(fn, json);
    }

    public async Task RefreshStaffAsync(Func<Incident, bool>? filter = null)
    {
        var incTask = _incidents.GetQueueAsync(openOnly: true, limit: 500);
        var unitsTask = _dispatch.GetUnitsAsync();
        var evacTask = _sb.Client.From<EvacCenter>().Get();
        var dispTask = _dispatch.GetActiveAsync();
        var agenciesTask = _agencyCache == null ? _dispatch.GetAgenciesAsync() : Task.FromResult(new List<Agency>());

        await Task.WhenAll(incTask, unitsTask, evacTask, dispTask, agenciesTask);

        if (_agencyCache == null)
            _agencyCache = agenciesTask.Result.ToDictionary(a => a.Id, a => a.Name);

        var incidents = incTask.Result;
        Incidents = incidents;
        var shown = filter == null ? incidents : incidents.Where(filter).ToList();

        var units = unitsTask.Result;
        var agencies = _agencyCache;
        var evac = evacTask.Result.Models;
        EvacCenters = evac;
        var dispatches = dispTask.Result;

        var incJson = ToJson(shown.Select(i => new { id = i.Id, title = i.Title, type = i.Type, priorityLabel = i.PriorityLabel, status = i.Status, severity = i.Severity, lat = i.Lat, lng = i.Lng }));
        var unitJson = ToJson(units.Select(u => new { id = u.Id, name = u.Name, agency = agencies.GetValueOrDefault(u.AgencyId), status = u.Status, capability = u.Capability, lat = u.Lat, lng = u.Lng }));
        var evacJson = ToJson(evac.Select(c => new { id = c.Id, name = c.Name, barangay = c.Barangay, occupancy = c.Occupancy, capacity = c.Capacity, status = c.Status, lat = c.Lat, lng = c.Lng }));

        var unitById = units.ToDictionary(u => u.Id);
        var incById = incidents.ToDictionary(i => i.Id);
        var lines = dispatches
            .Where(d => unitById.ContainsKey(d.UnitId) && incById.ContainsKey(d.IncidentId))
            .Select(d => new { unitLat = unitById[d.UnitId].Lat, unitLng = unitById[d.UnitId].Lng, incidentLat = incById[d.IncidentId].Lat, incidentLng = incById[d.IncidentId].Lng });
        var lineJson = ToJson(lines);

        await PushIfChanged("setIncidents", incJson, v => _lastInc = v, _lastInc);
        await PushIfChanged("setUnits", unitJson, v => _lastUnits = v, _lastUnits);
        await PushIfChanged("setEvacCenters", evacJson, v => _lastEvac = v, _lastEvac);
        await PushIfChanged("setDispatchLines", lineJson, v => _lastLines = v, _lastLines);

        // New critical incident -> toast + pulse
        var newCritical = incidents.Where(i => i.PriorityLabel == "critical" && !_seen.Contains(i.Id)).ToList();
        foreach (var i in incidents) _seen.Add(i.Id);
        if (!_firstLoad)
            foreach (var c in newCritical)
            {
                _toast.Show($"CRITICAL: {c.Title}", "critical");
                await PulseAsync(c.Id);
            }
        _firstLoad = false;
    }

    public async Task RefreshPublicAsync()
    {
        var incTask = _sb.Client.From<PublicIncident>().Get();
        var evacTask = _sb.Client.From<EvacCenter>().Get();
        await Task.WhenAll(incTask, evacTask);
        var inc = incTask.Result.Models;
        var evac = evacTask.Result.Models;
        EvacCenters = evac;
        var incJson = ToJson(inc.Select(i => new { id = i.Id, title = i.Title, type = i.Type, priorityLabel = i.PriorityLabel, status = i.Status, severity = i.Severity, lat = i.Lat, lng = i.Lng }));
        var evacJson = ToJson(evac.Select(c => new { id = c.Id, name = c.Name, barangay = c.Barangay, occupancy = c.Occupancy, capacity = c.Capacity, status = c.Status, lat = c.Lat, lng = c.Lng }));
        await PushIfChanged("setIncidents", incJson, v => _lastInc = v, _lastInc);
        await PushIfChanged("setEvacCenters", evacJson, v => _lastEvac = v, _lastEvac);
    }

    /// Shows a fixed set of incidents and units (responder mini map).
    public async Task ShowAssignmentAsync(Incident incident, Unit? unit)
    {
        if (_module == null) return;
        await _module.InvokeVoidAsync("setIncidents", ToJson(new[] { new { id = incident.Id, title = incident.Title, type = incident.Type, priorityLabel = incident.PriorityLabel, status = incident.Status, severity = incident.Severity, lat = incident.Lat, lng = incident.Lng } }));
        if (unit != null)
        {
            await _module.InvokeVoidAsync("setUnits", ToJson(new[] { new { id = unit.Id, name = unit.Name, agency = (string?)null, status = unit.Status, capability = unit.Capability, lat = unit.Lat, lng = unit.Lng } }));
            await _module.InvokeVoidAsync("setDispatchLines", ToJson(new[] { new { unitLat = unit.Lat, unitLng = unit.Lng, incidentLat = incident.Lat, incidentLng = incident.Lng } }));
        }
        await FlyToAsync(incident.Lat, incident.Lng);
    }

    public async ValueTask DisposeAsync()
    {
        if (_module != null) { try { await _module.DisposeAsync(); } catch { } }
    }
}
