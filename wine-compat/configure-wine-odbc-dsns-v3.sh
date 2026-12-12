#!/usr/bin/env bash
set -Eeuo pipefail

service_user="ttyx"
wine_prefix="/var/lib/ttyx-wine/prefix"
db_env="/etc/ttyx/game-db.env"
core_config="/opt/loltk/Server/coreconfig.xml"
service_name="ttyx-wine-core.service"
driver_name="MySQL ODBC 5.1 Driver"
schemas=(hp_account_head hp_game_head hp_log_head hp_gm_head hp_mall_head)

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run as root: curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/wine-compat/configure-wine-odbc-dsns.sh | sudo bash" >&2
  exit 1
fi
for bin in runuser getent wine xvfb-run systemctl find iconv; do
  command -v "$bin" >/dev/null 2>&1 || { echo "Missing dependency: $bin" >&2; exit 1; }
done
getent passwd "$service_user" >/dev/null || { echo "Missing service account ttyx." >&2; exit 1; }
[[ -r "$db_env" ]] || { echo "Missing $db_env; run configure-core-db.sh first." >&2; exit 1; }
[[ -f "$core_config" ]] || { echo "Missing $core_config." >&2; exit 1; }

# This root-owned file is written by configure-core-db.sh and contains a random
# hex password. Do not print its contents.
set -a
. "$db_env"
set +a
: "${DB_HOST:?Missing DB_HOST in $db_env}"
: "${DB_PORT:?Missing DB_PORT in $db_env}"
: "${DB_USER:?Missing DB_USER in $db_env}"
: "${DB_PASSWORD:?Missing DB_PASSWORD in $db_env}"
[[ "$DB_HOST" =~ ^[A-Za-z0-9.:-]+$ && "$DB_PORT" =~ ^[0-9]+$ && "$DB_USER" =~ ^[A-Za-z0-9_]+$ && "$DB_PASSWORD" =~ ^[A-Fa-f0-9]+$ ]] || {
  echo "Unexpected DB credential format; refusing to write it into the Wine registry." >&2
  exit 1
}

driver_file="$(find "$wine_prefix/drive_c" -type f -iname 'myodbc5.dll' -print -quit 2>/dev/null || true)"
[[ -n "$driver_file" ]] || { echo "MySQL ODBC driver DLL is missing from $wine_prefix." >&2; exit 1; }
driver_rel="${driver_file#"$wine_prefix/drive_c/"}"
driver_win="C:\\${driver_rel//\//\\}"
reg_escape() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
driver_reg="$(reg_escape "$driver_win")"
db_host_reg="$(reg_escape "$DB_HOST")"
db_user_reg="$(reg_escape "$DB_USER")"
db_pass_reg="$(reg_escape "$DB_PASSWORD")"

tmp="$(mktemp -d /var/lib/ttyx-wine/odbc-dsn.XXXXXX)"
chown "$service_user:$service_user" "$tmp"
chmod 0700 "$tmp"
trap 'rm -rf "$tmp"' EXIT
reg_utf8="$tmp/odbc-dsns.reg.utf8"
reg_file="$tmp/odbc-dsns.reg"
{
  printf 'Windows Registry Editor Version 5.00\n\n'
  printf '[HKEY_LOCAL_MACHINE\\Software\\ODBC\\ODBCINST.INI\\%s]\n' "$driver_name"
  printf '"Driver"="%s"\n' "$driver_reg"
  printf '"APILevel"="2"\n"ConnectFunctions"="YYY"\n"DriverODBCVer"="03.51"\n"FileUsage"="0"\n"SQLLevel"="1"\n\n'
  printf '[HKEY_LOCAL_MACHINE\\Software\\ODBC\\ODBCINST.INI\\ODBC Drivers]\n'
  printf '"%s"="Installed"\n\n' "$driver_name"
  printf '[HKEY_LOCAL_MACHINE\\Software\\ODBC\\ODBC.INI\\ODBC Data Sources]\n'
  for schema in "${schemas[@]}"; do
    printf '"%s"="%s"\n' "$schema" "$driver_name"
  done
  for schema in "${schemas[@]}"; do
    printf '\n[HKEY_LOCAL_MACHINE\\Software\\ODBC\\ODBC.INI\\%s]\n' "$schema"
    printf '"Driver"="%s"\n"SERVER"="%s"\n"PORT"="%s"\n"UID"="%s"\n"PWD"="%s"\n"DATABASE"="%s"\n"OPTION"="67108864"\n' "$driver_reg" "$db_host_reg" "$DB_PORT" "$db_user_reg" "$db_pass_reg" "$schema"
  done
  printf '[HKEY_CURRENT_USER\\Software\\ODBC\\ODBC.INI\\ODBC Data Sources]\n'
  for schema in "${schemas[@]}"; do
    printf '"%s"="%s"\n' "$schema" "$driver_name"
  done
  for schema in "${schemas[@]}"; do
    printf '\n[HKEY_CURRENT_USER\\Software\\ODBC\\ODBC.INI\\%s]\n' "$schema"
    printf '"Driver"="%s"\n"SERVER"="%s"\n"PORT"="%s"\n"UID"="%s"\n"PWD"="%s"\n"DATABASE"="%s"\n"OPTION"="67108864"\n'       "$driver_reg" "$db_host_reg" "$DB_PORT" "$db_user_reg" "$db_pass_reg" "$schema"
  done
} > "$reg_utf8"
{
  printf '\377\376'
  iconv -f UTF-8 -t UTF-16LE "$reg_utf8"
} > "$reg_file"
chown "$service_user:$service_user" "$reg_file"
chmod 0600 "$reg_file"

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
echo "Registering the MySQL ODBC driver and five private database DSNs in the ttyx Wine prefix..."
run_as_ttyx wine regedit /S "$reg_file"
echo "Ensuring ODBC Data Sources catalog entries are present..."
for schema in "${schemas[@]}"; do
  run_as_ttyx wine reg add 'HKCU\\Software\\ODBC\\ODBC.INI\\ODBC Data Sources' /v "$schema" /t REG_SZ /d "$driver_name" /f >/dev/null
  run_as_ttyx wine reg add 'HKLM\\Software\\ODBC\\ODBC.INI\\ODBC Data Sources' /v "$schema" /t REG_SZ /d "$driver_name" /f >/dev/null
done
run_as_ttyx wine reg add 'HKLM\\Software\\ODBC\\ODBCINST.INI\\ODBC Drivers' /v "$driver_name" /t REG_SZ /d Installed /f >/dev/null

run_as_ttyx wine reg query 'HKCU\Software\ODBC\ODBC.INI\hp_game_head' /v DATABASE >/dev/null
run_as_ttyx wine reg query 'HKLM\\Software\\ODBC\\ODBC.INI\\hp_game_head' /v DATABASE >/dev/null
echo "ODBC driver and DSNs registered; DB credentials were not printed."
echo "Restarting $service_name..."
systemctl start "$service_name"
was_active=0
trap - EXIT
echo "Check /var/log/ttyx-wine/servermanager.log and servermail.log for the next DB/table error."
