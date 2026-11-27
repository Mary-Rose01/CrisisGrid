namespace command_center.Models;

// Postgres enums are mapped as lowercase strings (exactly the enum labels in 001_base.sql).
public static class Roles
{
    public const string Admin = "admin", Dispatcher = "dispatcher", Responder = "responder", Facility = "facility", Citizen = "citizen";
    public static readonly string[] All = { Admin, Dispatcher, Responder, Facility, Citizen };
    public static bool IsStaff(string? r) => r is Admin or Dispatcher or Responder or Facility;
    public static bool IsOps(string? r) => r is Admin or Dispatcher;
}

public static class IncidentTypes
{
    public static readonly string[] All = { "typhoon", "flood", "earthquake", "fire", "landslide", "medical", "other" };
}

public static class IncidentStatuses
{
    public static readonly string[] All = { "reported", "verified", "assigned", "en_route", "on_scene", "resolved", "rejected" };
    public static readonly string[] Open = { "reported", "verified", "assigned", "en_route", "on_scene" };
}

public static class Priorities
{
    public static readonly string[] All = { "critical", "high", "medium", "low" };
}

public static class DispatchStatuses
{
    public static readonly string[] Active = { "confirmed", "en_route", "on_scene" };
}
