#!/usr/bin/env bash
set -Eeuo pipefail

service_user="ttyx"
wine_prefix="/var/lib/ttyx-wine/prefix"
env_file="/etc/ttyx/wine-core.env"
service_name="ttyx-wine-core.service"

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run as root: curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/wine-compat/install-odbc-manager.sh | sudo bash" >&2
  exit 1
fi
for bin in runuser getent winetricks xvfb-run wine systemctl; do
  command -v "$bin" >/dev/null 2>&1 || { echo "Missing dependency: $bin" >&2; exit 1; }
done
getent passwd "$service_user" >/dev/null || { echo "Missing service user ttyx." >&2; exit 1; }
if [[ -r "$env_file" ]]; then
  configured_prefix="$(sed -n 's/^WINEPREFIX=//p' "$env_file" | head -n1 | tr -d '"'"'\'')"
  [[ -z "$configured_prefix" ]] || wine_prefix="$configured_prefix"
fi
[[ -d /opt/loltk/Server ]] || { echo "Missing /opt/loltk/Server." >&2; exit 1; }
install -d -o "$service_user" -g "$service_user" /var/lib/ttyx-wine "$wine_prefix"

was_active=0
if systemctl is-active --quiet "$service_name"; then
  was_active=1
  systemctl stop "$service_name"
fi
restart_after_failure() {
  status=$?
  trap - EXIT
  if [[ "$was_active" -eq 1 ]]; then
    systemctl start "$service_name" || true
  fi
  exit "$status"
}
trap restart_after_failure EXIT

run_as_ttyx() {
  runuser -u "$service_user" -- env HOME=/var/lib/ttyx-wine WINEPREFIX="$wine_prefix" WINEDEBUG=-all xvfb-run -a "$@"
}

echo "Installing Microsoft's Windows ODBC manager (MDAC 2.8) into $wine_prefix..."
run_as_ttyx winetricks -q mdac28
echo "Setting Wine to prefer the native Windows ODBC manager..."
run_as_ttyx wine reg add 'HKCU\Software\Wine\DllOverrides' /v odbc32 /d native,builtin /f
echo "Restarting $service_name..."
systemctl start "$service_name"
was_active=0
trap - EXIT
echo "MDAC 2.8 and the native odbc32 override are installed. Check servermail/servermanager logs for SQLConnectA errors."
