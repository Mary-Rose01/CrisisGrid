using command_center.Models;
using command_center.Services;
using command_center.Shared;
using Xunit;

namespace CommandCenter.Tests;

public class CoreTests
{
    [Theory]
    [InlineData("admin", true, true)]
    [InlineData("dispatcher", true, true)]
    [InlineData("responder", true, false)]
    [InlineData("facility", true, false)]
    [InlineData("citizen", false, false)]
    [InlineData(null, false, false)]
    public void Roles_Helpers_MatchPermissionMatrix(string? role, bool expectedStaff, bool expectedOps)
    {
        Assert.Equal(expectedStaff, Roles.IsStaff(role));
        Assert.Equal(expectedOps, Roles.IsOps(role));
    }

    [Fact]
    public void SupabaseService_Err_ExtractsJsonErrorMessage()
    {
        var ex = new Exception("""{"message":"unit not available","code":"P0001"}""");
        Assert.Equal("unit not available", SupabaseService.Err(ex));
    }

    [Fact]
    public void SupabaseService_Err_ExtractsErrorDescription()
    {
        var ex = new Exception("""{"error":"invalid_grant","error_description":"Invalid login credentials"}""");
        Assert.Equal("Invalid login credentials", SupabaseService.Err(ex));
    }

    [Fact]
    public void SupabaseService_Err_FallsBackToPlainMessage()
    {
        var ex = new Exception("Network unreachable");
        Assert.Equal("Network unreachable", SupabaseService.Err(ex));
    }

    [Theory]
    [InlineData("en_route", "en route")]
    [InlineData("on_scene", "on scene")]
    [InlineData("status_verified", "status verified")]
    [InlineData(null, "")]
    public void Ui_Pretty_ReplacesUnderscores(string? input, string expected)
    {
        Assert.Equal(expected, Ui.Pretty(input));
    }

    [Theory]
    [InlineData("flood", "Flood")]
    [InlineData("en_route", "En route")]
    [InlineData("critical", "Critical")]
    [InlineData(null, "")]
    public void Ui_Title_CapitalizesFirstCharacter(string? input, string expected)
    {
        Assert.Equal(expected, Ui.Title(input));
    }

    [Fact]
    public void Ui_Ago_FormatsRecentTimestamps()
    {
        Assert.Equal("", Ui.Ago(null));
        Assert.Equal("just now", Ui.Ago(DateTime.UtcNow.AddSeconds(-15)));
        Assert.Equal("5m", Ui.Ago(DateTime.UtcNow.AddMinutes(-5)));
        Assert.Equal("3h", Ui.Ago(DateTime.UtcNow.AddHours(-3)));
        Assert.Equal("2d", Ui.Ago(DateTime.UtcNow.AddDays(-2)));
    }

    [Fact]
    public void Constants_ContainExpectedDomainValues()
    {
        Assert.Equal(5, Roles.All.Length);
        Assert.Contains("flood", IncidentTypes.All);
        Assert.DoesNotContain("resolved", IncidentStatuses.Open);
        Assert.DoesNotContain("rejected", IncidentStatuses.Open);
        Assert.Equal(new[] { "critical", "high", "medium", "low" }, Priorities.All);
        Assert.Equal(new[] { "confirmed", "en_route", "on_scene" }, DispatchStatuses.Active);
    }

    [Fact]
    public void LocalizationService_TogglesBetweenEnglishAndFilipino()
    {
        var loc = new LocalizationService();
        Assert.Equal("en", loc.Language);
        Assert.Equal("Report an incident", loc.T("report.heading"));

        loc.Toggle();
        Assert.Equal("fil", loc.Language);
        Assert.Equal("Mag-ulat ng insidente", loc.T("report.heading"));
        Assert.Equal("unknown.key", loc.T("unknown.key"));
    }
}
