#!/usr/bin/env bash
set -Eeuo pipefail

repo_root=/opt/loltk
compat_dir="$repo_root/wine-compat"
service=ttyx-wine-core.service

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run as root: sudo bash /opt/loltk/wine-compat/repair-linux-core-deploy.sh" >&2
  exit 1
fi
for bin in systemctl mariadb; do
  command -v "$bin" >/dev/null 2>&1 || { echo "Missing dependency: $bin" >&2; exit 1; }
done
[[ -f "/etc/systemd/system/$service" ]] || { echo "Missing systemd unit for $service." >&2; exit 1; }
[[ -f /opt/loltk/Server/coreconfig.xml ]] || { echo "Missing /opt/loltk/Server/coreconfig.xml." >&2; exit 1; }
for script in configure-core-db.sh fix-linux-table-case.sh configure-wine-odbc-dsns-v3.sh; do
  [[ -f "$compat_dir/$script" ]] || { echo "Missing $compat_dir/$script; update /opt/loltk first." >&2; exit 1; }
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

systemctl stop "$service"
echo "Core stopped. Creating and validating uppercase views for the recovered lowercase tables..."
bash "$compat_dir/fix-linux-table-case.sh"
echo "Rotating the exposed DB credential and updating core settings..."
bash "$compat_dir/configure-core-db.sh"
echo "Re-registering Wine ODBC with the rotated credential and starting the core..."
bash "$compat_dir/configure-wine-odbc-dsns-v3.sh"

if ! systemctl is-active --quiet "$service"; then
  echo "$service did not remain active after the restart." >&2
  exit 1
fi

echo "Core service is active. Current game gateway listeners:"
if command -v ss >/dev/null 2>&1; then
  ss -ltnp | grep -E ':(8902|8400|8405|8407)\b' || true
fi
echo "Credential rotation and database-name compatibility completed."
echo "A listening gateway is not proof of a successful mobile login; test with the rebuilt client next."
