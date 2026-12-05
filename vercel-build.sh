#!/usr/bin/env bash
set -euo pipefail

if [ -z "${SUPABASE_URL:-}" ] || [ -z "${SUPABASE_ANON_KEY:-}" ]; then
  echo "ERROR: SUPABASE_URL and SUPABASE_ANON_KEY environment variables must be set in Vercel Project Settings." >&2
  exit 1
fi

echo "==> Installing .NET 10 SDK..."
DOTNET_DIR="${HOME}/.dotnet"
curl -fsSL https://dot.net/v1/dotnet-install.sh -o /tmp/dotnet-install.sh
bash /tmp/dotnet-install.sh --channel 10.0 --install-dir "${DOTNET_DIR}"
export DOTNET_ROOT="${DOTNET_DIR}"
export PATH="${DOTNET_DIR}:${PATH}"

dotnet --version

echo "==> Generating command-center/wwwroot/appsettings.json..."
node -e '
const fs = require("fs");
const cfg = {
  SupabaseUrl: process.env.SUPABASE_URL,
  SupabaseAnonKey: process.env.SUPABASE_ANON_KEY
};
fs.writeFileSync("command-center/wwwroot/appsettings.json", JSON.stringify(cfg, null, 2) + "\n");
'

echo "==> Publishing Blazor WebAssembly command-center..."
dotnet publish command-center/command-center.csproj -c Release -o release

echo "==> Build complete. Output directory: release/wwwroot"
