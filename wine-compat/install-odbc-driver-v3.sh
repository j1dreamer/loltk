#!/usr/bin/env bash
set -Eeuo pipefail

repo_raw="https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/wine-compat/assets"
asset_sha="afa8ddddc102f76629cab9b498f69d64ae810eb6056e7b880a46a921333169bf"
vcredist_url="https://download.microsoft.com/download/5/B/C/5BC5DBB3-652D-4DCE-B14A-475AB85EEF6E/vcredist_x86.exe"
core_root="/opt/loltk"
wine_prefix="/var/lib/ttyx-wine/prefix"
service_user="ttyx"
asset="mysql-connector-odbc-5.1.5-win32.msi.xz"

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run as root: curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/wine-compat/install-odbc-driver-v3.sh | sudo bash" >&2
  exit 1
fi
for bin in curl sha256sum xz runuser wine xvfb-run usermod getent cut; do
  command -v "$bin" >/dev/null 2>&1 || { echo "Missing dependency: $bin" >&2; exit 1; }
done
getent passwd "$service_user" >/dev/null || {
  echo "Missing service account ttyx; install the Wine core service first." >&2
  exit 1
}
[[ -d "$core_root/Server" ]] || { echo "Missing $core_root/Server; extract the core archive first." >&2; exit 1; }

tmp="$(mktemp -d /tmp/loltk-odbc.XXXXXX)"
trap 'rm -rf "$tmp"' EXIT
chmod 0755 "$tmp"
echo "Downloading the original MySQL Connector/ODBC 5.1.5 x86 installer..."
for part in 00 01 02 03 04 05; do
  curl --fail --location --silent --show-error "$repo_raw/$asset.part$part" -o "$tmp/$asset.part$part"
done
cat "$tmp/$asset.part00" "$tmp/$asset.part01" "$tmp/$asset.part02" \
  "$tmp/$asset.part03" "$tmp/$asset.part04" "$tmp/$asset.part05" > "$tmp/$asset"
printf '%s  %s\n' "$asset_sha" "$tmp/$asset" | sha256sum -c -
xz -dc "$tmp/$asset" > "$tmp/odbc.msi"
chmod 0644 "$tmp/odbc.msi"

install -d -o "$service_user" -g "$service_user" /var/lib/ttyx-wine "$wine_prefix"
ttyx_home="$(getent passwd "$service_user" | cut -d: -f6)"
if [[ "$ttyx_home" != "/var/lib/ttyx-wine" ]]; then
  echo "Correcting ttyx's home directory from $ttyx_home to /var/lib/ttyx-wine..."
  usermod --home /var/lib/ttyx-wine "$service_user"
fi
run_as_ttyx() {
  runuser -u "$service_user" -- /bin/bash -c '
    export HOME="$1"
    export WINEPREFIX="$2" WINEDEBUG=-all
    shift 2
    cd "$HOME" || exit 1
    printf "Running as %s with HOME=%s\\n" "$(id -un)" "$HOME"
    exec xvfb-run -a "$@"
  ' _ /var/lib/ttyx-wine "$wine_prefix" "$@"
}
echo "Downloading the Visual C++ 2010 x86 runtime from Microsoft..."
curl --fail --location --silent --show-error --retry 3 "$vcredist_url" -o "$tmp/vcredist_x86.exe"
sha256sum "$tmp/vcredist_x86.exe"
chmod 0644 "$tmp/vcredist_x86.exe"
echo "Installing the Visual C++ 2010 x86 runtime into the ttyx Wine prefix..."
run_as_ttyx wine "$tmp/vcredist_x86.exe" /q /norestart
for dll in MSVCR100.dll MSVCP100.dll; do
  runtime_file="$(find "$wine_prefix/drive_c" -type f -iname "$dll" -print -quit 2>/dev/null || true)"
  if [[ -z "$runtime_file" ]]; then
    echo "Visual C++ installer returned, but $dll was not found under $wine_prefix/drive_c." >&2
    exit 1
  fi
  echo "Visual C++ runtime installed: $runtime_file"
done
echo "Installing the 32-bit ODBC driver into the ttyx Wine prefix..."
run_as_ttyx wine msiexec /i "$tmp/odbc.msi" /qn /norestart

driver_file="$(find "$wine_prefix/drive_c" -type f -iname 'myodbc5.dll' -print -quit 2>/dev/null || true)"
if [[ -z "$driver_file" ]]; then
  echo "MSI returned, but myodbc5.dll was not found under $wine_prefix/drive_c." >&2
  exit 1
fi
echo "MySQL ODBC driver installed: $driver_file"
echo "Next, set coreconfig.xml DB host/credentials and confirm MariaDB grants before starting ttyx-wine-core.service."
