#!/usr/bin/env bash
set -Eeuo pipefail

# Import the reviewed logical dump produced by mysql55-export.sh.
# This refuses to merge into existing game schemas.
dump="${1:-/opt/loltk/db-recovery/game-databases.sql.gz}"
schemas=(hp_account_head hp_game_head hp_log_head hp_gm_head)

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run as root: sudo bash $0 [dump.sql.gz]" >&2
  exit 1
fi
command -v mariadb >/dev/null 2>&1 || {
  echo "MariaDB client is missing. Install it with: apt-get update && apt-get install -y mariadb-client" >&2
  exit 1
}
command -v gzip >/dev/null 2>&1 || { echo "Missing dependency: gzip" >&2; exit 1; }
[[ -f "$dump" ]] || { echo "SQL dump not found: $dump" >&2; exit 1; }
gzip -t "$dump"

if ! mariadb --protocol=socket -uroot -NBe 'SELECT 1' >/dev/null; then
  echo "Could not connect to MariaDB as root over the local socket." >&2
  echo "Check: sudo mariadb -NBe 'SELECT VERSION();'" >&2
  exit 1
fi

existing=()
for schema in "${schemas[@]}"; do
  if mariadb --protocol=socket -uroot -NBe \
      "SELECT SCHEMA_NAME FROM INFORMATION_SCHEMA.SCHEMATA WHERE SCHEMA_NAME='${schema}'" | grep -qx "$schema"; then
    existing+=("$schema")
  fi
done
if ((${#existing[@]})); then
  printf 'Refusing to import because these schemas already exist: %s\n' "${existing[*]}" >&2
  echo "Back them up and resolve the conflict before rerunning. No database was changed." >&2
  exit 1
fi

echo "This will create four game schemas on the local MariaDB server and import their bundled records:"
printf '  %s\n' "${schemas[@]}"
read -r -p 'Type IMPORT GAME DATA to continue: ' answer </dev/tty
[[ "$answer" == 'IMPORT GAME DATA' ]] || { echo "Cancelled; no database was changed."; exit 1; }

echo "Importing..."
gzip -dc "$dump" | mariadb --protocol=socket -uroot

echo "Imported schemas and table counts:"
mariadb --protocol=socket -uroot -NBe \
  "SELECT s.SCHEMA_NAME, COUNT(t.TABLE_NAME) FROM INFORMATION_SCHEMA.SCHEMATA s LEFT JOIN INFORMATION_SCHEMA.TABLES t ON t.TABLE_SCHEMA=s.SCHEMA_NAME WHERE s.SCHEMA_NAME IN ('hp_account_head','hp_game_head','hp_log_head','hp_gm_head') GROUP BY s.SCHEMA_NAME ORDER BY s.SCHEMA_NAME"

if [[ -f /opt/loltk/backend/.env ]] && docker compose version >/dev/null 2>&1; then
  echo "Checking whether the account API's configured DB user can read its account table..."
  if ! (cd /opt/loltk/backend && docker compose --env-file .env exec -T account_api php -r '
$h=getenv("GAME_DB_HOST"); $p=getenv("GAME_DB_PORT") ?: "3306"; $n=getenv("GAME_DB_NAME") ?: "hp_account_head";
$u=getenv("GAME_DB_USER") ?: ""; echo "API DB endpoint: host=$h port=$p db=$n user=$u\\n";
try { $db=new PDO("mysql:host=$h;port=$p;dbname=$n",getenv("GAME_DB_USER"),getenv("GAME_DB_PASSWORD"),[PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION]); $db->query("SELECT 1 FROM t_mall_account LIMIT 1"); echo "DB connection and t_mall_account query: OK\n"; }
catch(Throwable $e) { fwrite(STDERR,"DB connection/table check failed: ".get_class($e)."\n"); exit(1); }
' ); then
    echo "The dump is imported, but the account API database user cannot read t_mall_account." >&2
    echo "Use SQLSTATE and DRIVER_CODE above to distinguish network, credentials, grants, or a missing table. Never paste GAME_DB_PASSWORD." >&2
    exit 1
  fi
else
  echo "Account API container not found; DB-user connectivity remains to be checked after deployment."
fi
