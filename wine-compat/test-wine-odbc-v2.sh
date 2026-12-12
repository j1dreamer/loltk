#!/usr/bin/env bash
set -Eeuo pipefail

service_user="ttyx"
wine_prefix="/var/lib/ttyx-wine/prefix"
db_env="/etc/ttyx/game-db.env"
driver_name="MySQL ODBC 5.1 Driver"

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run as root: curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/wine-compat/test-wine-odbc-v2.sh | sudo bash" >&2
  exit 1
fi
for bin in runuser getent wine xvfb-run find grep sed; do
  command -v "$bin" >/dev/null 2>&1 || { echo "Missing dependency: $bin" >&2; exit 1; }
done
getent passwd "$service_user" >/dev/null || { echo "Missing service account ttyx." >&2; exit 1; }
[[ -r "$db_env" ]] || { echo "Missing $db_env." >&2; exit 1; }
set -a
. "$db_env"
set +a
: "${DB_USER:?Missing DB_USER in $db_env}"
: "${DB_PASSWORD:?Missing DB_PASSWORD in $db_env}"
[[ "$DB_USER" =~ ^[A-Za-z0-9_]+$ && "$DB_PASSWORD" =~ ^[A-Fa-f0-9]+$ ]] || {
  echo "Unexpected DB credential format; refusing to embed it in the temporary smoke test." >&2
  exit 1
}
driver_file="$(find "$wine_prefix/drive_c" -type f -iname 'myodbc5.dll' -print -quit 2>/dev/null || true)"
[[ -n "$driver_file" ]] || { echo "FAIL: MySQL ODBC driver DLL is missing from the Wine prefix." >&2; exit 1; }

run_as_ttyx() {
  runuser -u "$service_user" -- env HOME=/var/lib/ttyx-wine WINEPREFIX="$wine_prefix" WINEDEBUG=-all xvfb-run -a "$@"
}

echo "Checking registered ODBC driver and DSNs..."
run_as_ttyx wine reg query 'HKLM\Software\ODBC\ODBCINST.INI\MySQL ODBC 5.1 Driver' /v Driver >/dev/null
run_as_ttyx wine reg query 'HKCU\Software\ODBC\ODBC.INI\ODBC Data Sources' /v hp_game_head >/dev/null
run_as_ttyx wine reg query 'HKLM\Software\ODBC\ODBC.INI\ODBC Data Sources' /v hp_game_head >/dev/null
echo "PASS: driver and user/system DSN catalog entries exist."

tmp="$(mktemp -d /var/lib/ttyx-wine/odbc-smoke.XXXXXX)"
chown "$service_user:$service_user" "$tmp"
chmod 0700 "$tmp"
trap 'rm -rf "$tmp"' EXIT
probe="$tmp/test-odbc.vbs"
cat > "$probe" <<VBS
On Error Resume Next
Dim cn, rs, state, nativeError, dsn, dsns
dsns = Array("hp_account_head", "hp_game_head", "hp_log_head", "hp_gm_head", "hp_mall_head")
For Each dsn In dsns
  Set cn = CreateObject("ADODB.Connection")
  If Err.Number <> 0 Then
    WScript.Echo "FAIL: ADODB.Connection is unavailable in this Wine prefix."
    WScript.Quit 10
  End If
  cn.ConnectionTimeout = 10
  Err.Clear
  cn.Open "Provider=MSDASQL.1;DSN=" & dsn & ";UID=$DB_USER;PWD=$DB_PASSWORD;"
  If Err.Number <> 0 Then
    state = "unknown"
    nativeError = 0
    If cn.Errors.Count > 0 Then
      state = cn.Errors(0).SQLState
      nativeError = cn.Errors(0).NativeError
    End If
    WScript.Echo "FAIL: ODBC connect for " & dsn & "; SQLSTATE=" & state & " native=" & nativeError
    WScript.Quit 11
  End If
  Err.Clear
  Set rs = cn.Execute("SELECT 1")
  If Err.Number <> 0 Then
    WScript.Echo "FAIL: SELECT 1 through " & dsn & " failed."
    WScript.Quit 12
  End If
  If CStr(rs.Fields(0).Value) <> "1" Then
    WScript.Echo "FAIL: SELECT 1 through " & dsn & " returned an unexpected value."
    WScript.Quit 13
  End If
  rs.Close
  If dsn = "hp_game_head" Then
    Err.Clear
    Set rs = cn.Execute("SELECT COUNT(*) FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_SCHEMA='hp_game_head' AND TABLE_NAME='t_guild'")
    If Err.Number <> 0 Then
      WScript.Echo "FAIL: Could not query the hp_game_head table catalog."
      WScript.Quit 14
    End If
    If CStr(rs.Fields(0).Value) <> "1" Then
      WScript.Echo "FAIL: hp_game_head.t_guild is missing."
      WScript.Quit 15
    End If
    rs.Close
  End If
  cn.Close
Next
WScript.Echo "PASS: all five ODBC DSNs, SELECT 1, and t_guild checks succeeded."
WScript.Quit 0
VBS
chown "$service_user:$service_user" "$probe"
chmod 0600 "$probe"

echo "Running a read-only database smoke test through Wine/MDAC/ODBC..."
probe_output="$tmp/probe.output"
set +e
run_as_ttyx wine cscript.exe //nologo "$probe" >"$probe_output" 2>&1
probe_status=$?
set -e
if [[ "$probe_status" -ne 0 ]] || ! grep -q 'PASS: all five ODBC DSNs' "$probe_output"; then
  echo "FAIL: Wine/ODBC smoke test did not report PASS (cscript exit=$probe_status)." >&2
  if [[ -s "$probe_output" ]]; then
    sed -E 's/((UID|PWD|USER|PASSWORD|User ID)=)[^;[:space:]]+/\\1[REDACTED]/Ig' "$probe_output" | grep -v '^X connection' || true
  else
    echo "No diagnostic output from cscript." >&2
  fi
  exit 1
fi
sed -E 's/((UID|PWD|USER|PASSWORD|User ID)=)[^;[:space:]]+/\\1[REDACTED]/Ig' "$probe_output" | grep -v '^X connection'
