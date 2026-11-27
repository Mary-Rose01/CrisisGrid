using System.Security.Claims;
using Microsoft.AspNetCore.Components.Authorization;

namespace command_center.Services;

public class SupabaseAuthStateProvider : AuthenticationStateProvider
{
    private readonly AuthService _auth;

    public SupabaseAuthStateProvider(AuthService auth)
    {
        _auth = auth;
        _auth.OnAuthChanged += () => NotifyAuthenticationStateChanged(GetAuthenticationStateAsync());
    }

    public override Task<AuthenticationState> GetAuthenticationStateAsync()
    {
        var p = _auth.CurrentProfile;
        if (p == null)
            return Task.FromResult(new AuthenticationState(new ClaimsPrincipal(new ClaimsIdentity())));

        var claims = new List<Claim>
        {
            new(ClaimTypes.NameIdentifier, p.Id.ToString()),
            new(ClaimTypes.Name, p.FullName ?? _auth.Email ?? "user"),
            new(ClaimTypes.Role, p.Role),
            new("agency_id", p.AgencyId?.ToString() ?? "")
        };
        return Task.FromResult(new AuthenticationState(
            new ClaimsPrincipal(new ClaimsIdentity(claims, "supabase"))));
    }
}
