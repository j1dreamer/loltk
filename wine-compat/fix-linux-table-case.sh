#!/usr/bin/env bash
set -Eeuo pipefail

# The original Windows game core issues uppercase table names. Linux MySQL
# defaults to case-sensitive table lookup, while the recovered dump uses lower
# case names. Keep the original tables and data intact; add mergeable uppercase
# views only where a case-sensitive server needs them.

schemas=(hp_account_head hp_game_head hp_log_head hp_gm_head)
db_env="${DB_ENV_FILE:-/etc/ttyx/game-db.env}"
tmp_cnf=""

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run as root: sudo bash /opt/loltk/wine-compat/fix-linux-table-case.sh" >&2
  exit 1
fi
for bin in mariadb; do
  command -v "$bin" >/dev/null 2>&1 || { echo "Missing dependency: $bin" >&2; exit 1; }
done
[[ -r "$db_env" ]] || { echo "Missing $db_env; configure the game-core DB first." >&2; exit 1; }
[[ "$(stat -c '%u' "$db_env")" == 0 ]] || { echo "$db_env must be owned by root." >&2; exit 1; }
set -a
# This is a root-owned file written by configure-core-db.sh.
. "$db_env"
set +a
: "${DB_HOST:?Missing DB_HOST in $db_env}"
: "${DB_PORT:?Missing DB_PORT in $db_env}"
: "${DB_USER:?Missing DB_USER in $db_env}"
: "${DB_PASSWORD:?Missing DB_PASSWORD in $db_env}"
[[ "$DB_HOST" =~ ^[A-Za-z0-9.:-]+$ && "$DB_PORT" =~ ^[0-9]+$ && "$DB_USER" =~ ^[A-Za-z0-9_]+$ && "$DB_PASSWORD" =~ ^[A-Fa-f0-9]+$ ]] || {
  echo "Unexpected DB connection settings in $db_env; refusing to create a client file." >&2
  exit 1
}

root_sql() { mariadb --protocol=socket -uroot -NBe "$1"; }
root_sql 'SELECT 1' >/dev/null || { echo "Cannot connect to local MariaDB as root." >&2; exit 1; }

for schema in "${schemas[@]}"; do
  found="$(root_sql "SELECT COUNT(*) FROM INFORMATION_SCHEMA.SCHEMATA WHERE SCHEMA_NAME='${schema}'")"
  [[ "$found" == 1 ]] || { echo "Required schema is missing: $schema" >&2; exit 1; }
done

umask 077
tmp_cnf="$(mktemp /tmp/ttyx-case-check.XXXXXX.cnf)"
trap 'rm -f "$tmp_cnf"' EXIT
chmod 0600 "$tmp_cnf"
cat >"$tmp_cnf" <<EOF
[client]
host=$DB_HOST
port=$DB_PORT
user=$DB_USER
password=$DB_PASSWORD
EOF

case_mode="$(root_sql 'SELECT @@lower_case_table_names')"
created=0
checked=0
for schema in "${schemas[@]}"; do
  tables="$(root_sql "SELECT TABLE_NAME FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_SCHEMA='${schema}' AND TABLE_TYPE='BASE TABLE' AND BINARY TABLE_NAME <> BINARY UPPER(TABLE_NAME) ORDER BY TABLE_NAME")"
  while IFS= read -r table; do
    [[ -n "$table" ]] || continue
    [[ "$table" =~ ^[A-Za-z0-9_]+$ ]] || { echo "Unexpected table identifier in $schema; refusing to continue." >&2; exit 1; }
    upper="$(printf '%s' "$table" | LC_ALL=C tr '[:lower:]' '[:upper:]')"
    target_object="$upper"
    if [[ "$case_mode" != 0 ]]; then
      # Servers configured to fold identifiers already resolve the core's
      # uppercase SQL names to the lowercase physical table.
      target_object="$table"
      target_type="BASE TABLE"
    else
      target_type="$(root_sql "SELECT TABLE_TYPE FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_SCHEMA='${schema}' AND BINARY TABLE_NAME=BINARY '${upper}' LIMIT 1")"
    fi

    if [[ "$case_mode" == 0 && -z "$target_type" ]]; then
      root_sql "CREATE ALGORITHM=MERGE SQL SECURITY DEFINER VIEW \`${schema}\`.\`${upper}\` AS SELECT * FROM \`${schema}\`.\`${table}\`"
      target_type=VIEW
      ((created+=1))
    elif [[ "$case_mode" == 0 && "$target_type" == BASE\ TABLE ]]; then
      echo "Ambiguous case-colliding base tables exist: $schema.$table and $schema.$upper. Resolve the duplicate before continuing." >&2
      exit 1
    elif [[ "$case_mode" == 0 && "$target_type" == VIEW ]]; then
      definition="$(root_sql "SELECT VIEW_DEFINITION FROM INFORMATION_SCHEMA.VIEWS WHERE TABLE_SCHEMA='${schema}' AND BINARY TABLE_NAME=BINARY '${upper}' LIMIT 1")"
      normalized="$(printf '%s' "$definition" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
      [[ "$normalized" == *"$table"* ]] || {
        echo "An uppercase view already exists but does not reference $schema.$table; refusing to overwrite it." >&2
        exit 1
      }
    fi

    [[ "$target_type" == VIEW || "$case_mode" != 0 ]] || {
      echo "Could not create or locate the uppercase compatibility object $schema.$upper." >&2
      exit 1
    }
    source_cols="$(root_sql "SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA='${schema}' AND BINARY TABLE_NAME=BINARY '${table}'")"
    target_cols="$(root_sql "SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA='${schema}' AND BINARY TABLE_NAME=BINARY '${target_object}'")"
    [[ "$source_cols" == "$target_cols" && "$source_cols" -gt 0 ]] || {
      echo "Column check failed for $schema.$table -> $schema.$upper." >&2
      exit 1
    }
    mariadb --defaults-extra-file="$tmp_cnf" --protocol=tcp -NBe "SELECT * FROM \`${schema}\`.\`${upper}\` LIMIT 0" >/dev/null || {
      echo "The game-core DB user cannot read the uppercase object $schema.$upper." >&2
      exit 1
    }
    ((checked+=1))
  done <<< "$tables"
done

echo "Case compatibility check passed: $created uppercase views created; $checked table names verified through the game DB user."
echo "Original lowercase tables and their data were left intact."
