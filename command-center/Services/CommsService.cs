using command_center.Models;
using static Supabase.Postgrest.Constants;

namespace command_center.Services;

public class CommsService
{
    private readonly SupabaseService _sb;
    private readonly AuthService _auth;

    public CommsService(SupabaseService sb, AuthService auth)
    {
        _sb = sb;
        _auth = auth;
    }

    public async Task<List<Message>> GetAnnouncementsAsync(int limit = 50) =>
        (await _sb.Client.From<Message>()
            .Filter("is_announcement", Operator.Equals, "true")
            .Order("created_at", Ordering.Descending)
            .Limit(limit)
            .Get()).Models;

    public async Task<List<Message>> GetStaffChannelAsync(int limit = 100) =>
        (await _sb.Client.From<Message>()
            .Filter("is_announcement", Operator.Equals, "false")
            .Filter("incident_id", Operator.Is, "null")
            .Order("created_at", Ordering.Ascending)
            .Limit(limit)
            .Get()).Models;

    public async Task<List<Message>> GetIncidentThreadAsync(Guid incidentId, int limit = 100) =>
        (await _sb.Client.From<Message>()
            .Filter("incident_id", Operator.Equals, incidentId.ToString())
            .Filter("is_announcement", Operator.Equals, "false")
            .Order("created_at", Ordering.Ascending)
            .Limit(limit)
            .Get()).Models;

    public async Task SendAsync(string body, Guid? incidentId = null, bool isAnnouncement = false)
    {
        var uid = _auth.UserId ?? throw new Exception("Not signed in.");
        await _sb.Client.From<Message>().Insert(new Message
        {
            IncidentId = incidentId,
            SenderId = uid,
            Body = body.Trim(),
            IsAnnouncement = isAnnouncement
        });
    }

    public async Task<Dictionary<Guid, string>> GetSenderNamesAsync()
    {
        var profiles = (await _sb.Client.From<Profile>().Get()).Models;
        return profiles.ToDictionary(p => p.Id, p => string.IsNullOrWhiteSpace(p.FullName) ? p.Role : $"{p.FullName} ({p.Role})");
    }
}
