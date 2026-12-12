#!/usr/bin/env bash
set -Eeuo pipefail

repo_root=/opt/loltk
service=ttyx-wine-core.service

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run as root: sudo bash /opt/loltk/wine-compat/repair-linux-core-deploy.sh" >&2
  exit 1
fi
for bin in systemctl mariadb ss find stat date sleep grep sed tail head cut sort cat curl journalctl; do
  command -v "$bin" >/dev/null 2>&1 || { echo "Missing dependency: $bin" >&2; exit 1; }
done
[[ -f "/etc/systemd/system/$service" ]] || { echo "Missing systemd unit for $service." >&2; exit 1; }
[[ -f /opt/loltk/Server/coreconfig.xml ]] || { echo "Missing /opt/loltk/Server/coreconfig.xml." >&2; exit 1; }

if [[ "${1:-}" == "--check" ]]; then
  echo "Read-only core status (no configuration or database changes):"
  systemctl show "$service" -p ActiveState -p SubState -p ExecMainStatus -p NRestarts
  listeners="$(ss -ltnp)"
  printf '%s\n' "$listeners" | grep -E ':(8902|8400|8405|8407)\b' || true
  errors_found=0
  for component in servermanager servermail servergateway serverbattle serverlog; do
    log_dir="/opt/loltk/Server/$component/log"
    latest="$(find "$log_dir" -maxdepth 1 -type f -name '*.log' -printf '%T@ %p\n' 2>/dev/null | sort -nr | head -n1 | cut -d' ' -f2- || true)"
    if [[ -n "$latest" ]]; then
      errors="$(grep -Ei '(<Error>|\[Error\]|wine:.*(err:|unimplemented)|exited during startup|failed)' "$latest" | tail -n 12 || true)"
      if [[ -n "$errors" ]]; then
        echo "=== $component errors ==="
        printf '%s\n' "$errors" | sed -E 's/(password\()[^)]*/\1[REDACTED]/Ig; s/((PWD|PASSWORD)=)[^;[:space:]]+/\1[REDACTED]/Ig'
        errors_found=1
      fi
    fi
  done
  if ! printf '%s\n' "$listeners" | grep -Eq '(^|[[:space:]])[^[:space:]]*:8902[[:space:]]'; then
    echo "Gateway 8902 is not currently listening." >&2
    exit 1
  fi
  if [[ "$errors_found" -ne 0 ]]; then exit 1; fi
  echo "PASS: gateway is listening and no recent component error lines were found."
  exit 0
fi

download_dir="$(mktemp -d /tmp/loltk-core-repair.XXXXXX)"
chmod 0700 "$download_dir"
trap 'rm -rf "$download_dir"' EXIT
raw_base=https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/wine-compat
for script in configure-core-db.sh fix-linux-table-case.sh configure-wine-odbc-dsns-v3.sh; do
  curl -fsSL "$raw_base/$script" -o "$download_dir/$script" || {
    echo "Could not download the current $script from the repository; no service was stopped." >&2
    exit 1
  }
done

# Fail before stopping the running service if the required schemas/routines
# haven't been imported. The current DB password is rotated below because an
# earlier diagnostic log exposed it.
mariadb --protocol=socket -uroot -NBe 'SELECT 1' >/dev/null || {
  echo "Cannot connect to local MariaDB as root." >&2
  exit 1
}
for schema in hp_account_head hp_game_head hp_log_head hp_gm_head; do
  count="$(mariadb --protocol=socket -uroot -NBe \
    "SELECT COUNT(*) FROM INFORMATION_SCHEMA.SCHEMATA WHERE SCHEMA_NAME='${schema}'")"
  [[ "$count" == 1 ]] || { echo "Required schema is missing: $schema" >&2; exit 1; }
done
missing_routines="$(mariadb --protocol=socket -uroot -NBe \
  "SELECT expected.name FROM (SELECT 'P_LOGINSERVER_CHECKACCOUNT2' AS name UNION ALL SELECT 'P_GET_PLAYER_DATA' UNION ALL SELECT 'P_GET_PLAYER_DATA_BY_ID') expected LEFT JOIN INFORMATION_SCHEMA.ROUTINES r ON r.ROUTINE_SCHEMA='hp_game_head' AND r.ROUTINE_NAME=expected.name WHERE r.ROUTINE_NAME IS NULL")"
[[ -z "$missing_routines" ]] || {
  echo "Required login/player procedures are missing from hp_game_head: ${missing_routines//$'\n'/, }" >&2
  echo "Restore the source routines before deployment." >&2
  exit 1
}
account_table="$(mariadb --protocol=socket -uroot -NBe \
  "SELECT COUNT(*) FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_SCHEMA='hp_account_head' AND TABLE_NAME='t_mall_account' AND TABLE_TYPE='BASE TABLE'")"
[[ "$account_table" == 1 ]] || { echo "Required account table hp_account_head.t_mall_account is missing." >&2; exit 1; }

# Remember current log offsets so the post-start check only examines this run.
components=(servermanager servermail servergateway serverbattle serverlog)
declare -A previous_log previous_size
for component in "${components[@]}"; do
  log_dir="/opt/loltk/Server/$component/log"
  latest="$(find "$log_dir" -maxdepth 1 -type f -name '*.log' -printf '%T@ %p\n' 2>/dev/null | sort -nr | head -n1 | cut -d' ' -f2- || true)"
  previous_log[$component]="$latest"
  if [[ -n "$latest" ]]; then previous_size[$component]="$(stat -c '%s' "$latest")"; else previous_size[$component]=0; fi
done

systemctl stop "$service"
echo "Core stopped. Creating and validating uppercase views for the recovered lowercase tables..."
bash "$download_dir/fix-linux-table-case.sh"
echo "Rotating the exposed DB credential and updating core settings..."
bash "$download_dir/configure-core-db.sh"
echo "Re-registering Wine ODBC with the rotated credential and starting the core..."
bash "$download_dir/configure-wine-odbc-dsns-v3.sh"

echo "Waiting up to 45 seconds for the game gateway to listen on port 8902..."
listeners=""
gateway_ready=0
for ((attempt=1; attempt<=45; attempt++)); do
  listeners="$(ss -ltnp)"
  if printf '%s\n' "$listeners" | grep -Eq '(^|[[:space:]])[^[:space:]]*:8902[[:space:]]'; then
    gateway_ready=1
    break
  fi
  if ! systemctl is-active --quiet "$service"; then
    break
  fi
  sleep 1
done

echo "Current core listeners:"
printf '%s\n' "$listeners" | grep -E ':(8902|8400|8405|8407)\b' || true
if [[ "$gateway_ready" -ne 1 ]]; then
  echo "Gateway 8902 did not start. Capturing sanitized service/component diagnostics:" >&2
  systemctl show "$service" -p ActiveState -p SubState -p ExecMainStatus -p NRestarts >&2 || true
  journalctl -u "$service" --since '5 minutes ago' --no-pager 2>/dev/null \
    | grep -Ei 'failed|error|exited|restart|wine:' | tail -n 25 \
    | sed -E 's/(password\()[^)]*/\1[REDACTED]/Ig; s/((PWD|PASSWORD)=)[^;[:space:]]+/\1[REDACTED]/Ig' >&2 || true
  for component in servermanager servermail servergateway serverbattle serverlog; do
    log_dir="/opt/loltk/Server/$component/log"
    latest="$(find "$log_dir" -maxdepth 1 -type f -name '*.log' -printf '%T@ %p\n' 2>/dev/null | sort -nr | head -n1 | cut -d' ' -f2- || true)"
    if [[ -n "$latest" ]]; then
      errors="$(grep -Ei '(<Error>|\[Error\]|wine:.*(err:|unimplemented)|exited during startup|failed)' "$latest" | tail -n 12 || true)"
      if [[ -n "$errors" ]]; then
        echo "=== $component errors ===" >&2
        printf '%s\n' "$errors" | sed -E 's/(password\()[^)]*/\1[REDACTED]/Ig; s/((PWD|PASSWORD)=)[^;[:space:]]+/\1[REDACTED]/Ig' >&2
      fi
    fi
  done
  for log in /var/log/ttyx-wine/*.log; do
    [[ -f "$log" ]] || continue
    errors="$(grep -Ei 'wine:.*(err:|unimplemented|failed)|exited during startup|failed' "$log" | tail -n 8 || true)"
    if [[ -n "$errors" ]]; then
      echo "=== $(basename "$log") ===" >&2
      printf '%s\n' "$errors" | sed -E 's/(password\()[^)]*/\1[REDACTED]/Ig; s/((PWD|PASSWORD)=)[^;[:space:]]+/\1[REDACTED]/Ig' >&2
    fi
  done
  echo "Core is not ready for a client session; deployment validation failed." >&2
  exit 1
fi
echo "Game gateway is listening."

sleep 10
active_since="$(systemctl show -p ActiveEnterTimestamp --value "$service")"
active_epoch="$(date -d "$active_since" +%s)"
db_errors=0
for component in servermanager servermail; do
  log_dir="/opt/loltk/Server/$component/log"
  latest="$(find "$log_dir" -maxdepth 1 -type f -name '*.log' -printf '%T@ %p\n' 2>/dev/null | sort -nr | head -n1 | cut -d' ' -f2- || true)"
  if [[ -z "$latest" || "$(stat -c '%Y' "$latest")" -lt "$active_epoch" ]]; then
    echo "No fresh $component log was created after the service restart." >&2
    db_errors=1
    continue
  fi
  if [[ "$latest" == "${previous_log[$component]}" ]]; then
    current_size="$(stat -c '%s' "$latest")"
    if [[ "$current_size" -ge "${previous_size[$component]}" ]]; then
      offset=$((previous_size[$component] + 1))
      new_output="$(tail -c "+$offset" "$latest")"
    else
      new_output="$(cat "$latest")"
    fi
  else
    new_output="$(cat "$latest")"
  fi
  errors="$(printf '%s\n' "$new_output" | grep -Ei '(<Error>|\[Error\]).*(42S02|42S22|1146|1054|doesn.t exist|unknown column)' || true)"
  if [[ -n "$errors" ]]; then
    echo "Fresh database/table errors from $component (credentials redacted):" >&2
    printf '%s\n' "$errors" | sed -E 's/(password\()[^)]*/\1[REDACTED]/Ig; s/((PWD|PASSWORD)=)[^;[:space:]]+/\1[REDACTED]/Ig' >&2
    db_errors=1
  fi
done
if [[ "$db_errors" -ne 0 ]]; then
  echo "Core is not ready for a client session; deployment validation failed." >&2
  exit 1
fi
echo "Credential rotation and database-name compatibility completed."
echo "A listening gateway is not proof of a successful mobile login; test with the rebuilt client next."
