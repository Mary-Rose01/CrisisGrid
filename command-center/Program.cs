using command_center;
using command_center.Services;
using Microsoft.AspNetCore.Components.Authorization;
using Microsoft.AspNetCore.Components.Web;
using Microsoft.AspNetCore.Components.WebAssembly.Hosting;
using Microsoft.JSInterop;

var builder = WebAssemblyHostBuilder.CreateDefault(args);
builder.RootComponents.Add<App>("#app");
builder.RootComponents.Add<HeadOutlet>("head::after");

builder.Services.AddScoped(sp => new HttpClient { BaseAddress = new Uri(builder.HostEnvironment.BaseAddress) });

var url = builder.Configuration["SupabaseUrl"] ?? throw new InvalidOperationException("SupabaseUrl missing in appsettings.json");
var key = builder.Configuration["SupabaseAnonKey"] ?? throw new InvalidOperationException("SupabaseAnonKey missing in appsettings.json");

builder.Services.AddSingleton(sp =>
    new SupabaseService(url, key, new LocalStorageSessionHandler((IJSInProcessRuntime)sp.GetRequiredService<IJSRuntime>())));
builder.Services.AddSingleton<AuthService>();
builder.Services.AddSingleton<LocalizationService>();
builder.Services.AddSingleton<LiveTicker>();
builder.Services.AddSingleton<ToastService>();
builder.Services.AddSingleton<IncidentService>();
builder.Services.AddSingleton<DispatchService>();
builder.Services.AddSingleton<EvacService>();
builder.Services.AddSingleton<InventoryService>();
builder.Services.AddSingleton<CommsService>();
builder.Services.AddSingleton<OpsIntelligenceService>();
builder.Services.AddScoped<MapService>();
builder.Services.AddScoped<RealtimeService>();

builder.Services.AddAuthorizationCore();
builder.Services.AddCascadingAuthenticationState();
builder.Services.AddSingleton<AuthenticationStateProvider, SupabaseAuthStateProvider>();

var host = builder.Build();

// Restore the persisted session + profile before first render so refresh keeps you signed in.
await host.Services.GetRequiredService<AuthService>().InitializeAsync();

await host.RunAsync();
