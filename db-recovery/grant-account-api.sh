#!/usr/bin/env bash
set -Eeuo pipefail

container="${LOLTK_ACCOUNT_CONTAINER:-backend-account_api-1}"
if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run as root: curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/db-recovery/grant-account-api.sh | sudo bash" >&2
  exit 1
fi
command -v docker >/dev/null 2>&1 || { echo "Docker is required." >&2; exit 1; }
command -v mariadb >/dev/null 2>&1 || { echo "Install mariadb-client first: apt-get install -y mariadb-client" >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "Python 3 is required." >&2; exit 1; }
docker inspect "$container" >/dev/null 2>&1 || { echo "Account API container not found: $container" >&2; exit 1; }

echo "Granting the account API configured user access to hp_account_head only..."
docker inspect "$container" | python3 -c '
import json, re, sys
obj = json.load(sys.stdin)[0]
env = dict(item.split("=", 1) for item in obj["Config"].get("Env", []) if "=" in item)
user = env.get("GAME_DB_USER", "")
password = env.get("GAME_DB_PASSWORD", "")
database = env.get("GAME_DB_NAME", "hp_account_head")
if not re.fullmatch(r"[A-Za-z0-9_]+", user):
    raise SystemExit("GAME_DB_USER is missing or has unsupported characters")
if not password or "\x00" in password:
    raise SystemExit("GAME_DB_PASSWORD is missing or invalid")
if database != "hp_account_head":
    raise SystemExit("Expected GAME_DB_NAME=hp_account_head; refusing to grant a different schema")
def quote(value):
    return "\x27" + value.replace("\\", "\\\\").replace("\x27", "\\\x27") + "\x27"
account = quote(user) + "@\x27%\x27"
print("CREATE USER IF NOT EXISTS " + account + " IDENTIFIED BY " + quote(password) + ";")
print("ALTER USER " + account + " IDENTIFIED BY " + quote(password) + ";")
print("GRANT SELECT, INSERT, UPDATE, DELETE ON hp_account_head.* TO " + account + ";")
' | mariadb --protocol=socket -uroot

echo "Testing from the account API container..."
docker exec "$container" php -r '
$h=getenv("GAME_DB_HOST"); $p=getenv("GAME_DB_PORT") ?: "3306"; $n=getenv("GAME_DB_NAME") ?: "hp_account_head";
try { $db=new PDO("mysql:host=$h;port=$p;dbname=$n",getenv("GAME_DB_USER"),getenv("GAME_DB_PASSWORD"),[PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION]); $db->query("SELECT 1 FROM t_mall_account LIMIT 1"); echo "Account API DB connection and t_mall_account query: OK\n"; }
catch(PDOException $e) { $i=$e->errorInfo ?? []; fwrite(STDERR,"DB check failed: SQLSTATE=".($i[0] ?? $e->getCode())." DRIVER_CODE=".($i[1] ?? "unknown")."\n"); exit(1); }
'
