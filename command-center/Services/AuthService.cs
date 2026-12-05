using command_center.Models;
using Supabase.Gotrue;
using static Supabase.Postgrest.Constants;

namespace command_center.Services;

public class AuthService
{
    private readonly SupabaseService _sb;
    public Profile? CurrentProfile { get; private set; }
    public string? Email { get; private set; }
    public string? LastError { get; private set; }
    public event Action? OnAuthChanged;

    public AuthService(SupabaseService sb) => _sb = sb;

    public bool IsSignedIn => CurrentProfile != null;
    public string? Role => CurrentProfile?.Role;
    public Guid? UserId => CurrentProfile?.Id;

    public async Task InitializeAsync()
    {
        await _sb.InitializeAsync();
        await LoadProfileAsync();
    }

    public async Task SignInAsync(string email, string password)
    {
        var session = await _sb.Client.Auth.SignIn(email, password);
        if (session?.User == null) throw new Exception("Sign in failed.");
        await LoadProfileAsync();
    }

    /// Returns true when signed in immediately (email confirmation OFF).
    /// Optional staff onboarding fields are stored safely in user metadata; Postgres always
    /// assigns role='citizen' and approval_status='pending' until an Admin approves.
    public async Task<bool> SignUpAsync(
        string fullName,
        string email,
        string password,
        string? requestedRole = null,
        Guid? requestedAgencyId = null,
        string? requestNote = null)
    {
        var data = new Dictionary<string, object> { { "full_name", fullName } };
        if (!string.IsNullOrWhiteSpace(requestedRole) && requestedRole != Roles.Citizen)
        {
            data["requested_role"] = requestedRole;
            if (requestedAgencyId.HasValue) data["requested_agency_id"] = requestedAgencyId.Value.ToString();
            if (!string.IsNullOrWhiteSpace(requestNote)) data["request_note"] = requestNote.Trim();
        }

        var state = await _sb.Client.Auth.SignUpAsync(
            Supabase.Gotrue.Constants.SignUpType.Email,
            email,
            password,
            new SignUpOptions { Data = data });
        if (state?.Session?.AccessToken == null) return false;
        await LoadProfileAsync();
        return true;
    }

    public async Task SignOutAsync()
    {
        try { await _sb.Client.Auth.SignOut(); } catch { /* ignore */ }
        CurrentProfile = null;
        Email = null;
        OnAuthChanged?.Invoke();
    }

    public async Task LoadProfileAsync()
    {
        LastError = null;
        var user = _sb.Client.Auth.CurrentUser;
        if (user?.Id == null)
        {
            CurrentProfile = null;
            Email = null;
        }
        else
        {
            Email = user.Email;
            try
            {
                CurrentProfile = await _sb.Client.From<Profile>()
                    .Filter("id", Operator.Equals, user.Id)
                    .Single();
            }
            catch (Exception ex) { CurrentProfile = null; LastError = SupabaseService.Err(ex); }
            if (CurrentProfile == null && LastError == null) LastError = "No profiles row found for this user (id " + user.Id + ").";
        }
        OnAuthChanged?.Invoke();
    }

    public string HomeRoute() => Role switch
    {
        Roles.Citizen => "/report",
        Roles.Responder => "/my-assignments",
        Roles.Facility => "/evac",
        Roles.Dispatcher or Roles.Admin => "/dashboard",
        _ => "/login"
    };
}
