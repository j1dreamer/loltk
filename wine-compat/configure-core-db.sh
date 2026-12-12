#!/usr/bin/env bash
set -Eeuo pipefail

core_root="/opt/loltk/Server"
config="$core_root/coreconfig.xml"
db_host="172.17.0.1"
db_user="ttyx_game_core"
db_env="/etc/ttyx/game-db.env"

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run as root: sudo bash /opt/loltk/wine-compat/configure-core-db.sh" >&2
  exit 1
fi
for bin in mariadb openssl python3 systemctl install; do
  command -v "$bin" >/dev/null 2>&1 || { echo "Missing dependency: $bin" >&2; exit 1; }
done
[[ -f "$config" ]] || { echo "Missing $config; extract the game core first." >&2; exit 1; }
if systemctl is-active --quiet ttyx-wine-core.service; then
  echo "Stop ttyx-wine-core.service before changing its database config." >&2
  exit 1
fi

if ! mariadb --protocol=socket -uroot -NBe 'SELECT 1' >/dev/null; then
  echo "Could not connect to MariaDB as root over the local socket." >&2
  exit 1
fi
for schema in hp_account_head hp_game_head hp_log_head hp_gm_head; do
  found="$(mariadb --protocol=socket -uroot -NBe \
    "SELECT COUNT(*) FROM INFORMATION_SCHEMA.SCHEMATA WHERE SCHEMA_NAME='${schema}'")"
  [[ "$found" == "1" ]] || { echo "Required schema is missing: $schema" >&2; exit 1; }
done
routines="$(mariadb --protocol=socket -uroot -NBe \
  "SELECT COUNT(*) FROM INFORMATION_SCHEMA.ROUTINES WHERE ROUTINE_SCHEMA IN ('hp_account_head','hp_game_head','hp_log_head','hp_gm_head')")"
if [[ "$routines" == "0" ]]; then
  echo "No game stored routines are installed yet. Run restore-game-routines.sh first." >&2
  exit 1
fi

db_password="$(openssl rand -hex 32)"
install -d -m 0750 /etc/ttyx
umask 077
cat > "$db_env" <<EOF
DB_HOST=$db_host
DB_PORT=3306
DB_USER=$db_user
DB_PASSWORD=$db_password
EOF
chown root:ttyx "$db_env"
chmod 0640 "$db_env"

echo "Creating a scoped game-core DB user and the missing optional mall schema..."
mariadb --protocol=socket -uroot <<SQL
CREATE DATABASE IF NOT EXISTS hp_mall_head DEFAULT CHARACTER SET utf8;
CREATE USER IF NOT EXISTS '${db_user}'@'%' IDENTIFIED BY '${db_password}';
ALTER USER '${db_user}'@'%' IDENTIFIED BY '${db_password}';
GRANT SELECT, INSERT, UPDATE, DELETE, EXECUTE, CREATE TEMPORARY TABLES, LOCK TABLES ON hp_account_head.* TO '${db_user}'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE, EXECUTE, CREATE TEMPORARY TABLES, LOCK TABLES ON hp_game_head.* TO '${db_user}'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE, EXECUTE, CREATE TEMPORARY TABLES, LOCK TABLES ON hp_log_head.* TO '${db_user}'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE, EXECUTE, CREATE TEMPORARY TABLES, LOCK TABLES ON hp_gm_head.* TO '${db_user}'@'%';
GRANT SELECT, INSERT, UPDATE, DELETE, EXECUTE, CREATE TEMPORARY TABLES, LOCK TABLES ON hp_mall_head.* TO '${db_user}'@'%';
SQL

client_cnf="$(mktemp /root/.ttyx-game-db.XXXXXX.cnf)"
trap 'rm -f "$client_cnf"' EXIT
cat > "$client_cnf" <<EOF
[client]
user=$db_user
password=$db_password
EOF
chmod 0600 "$client_cnf"
if ! mariadb --defaults-extra-file="$client_cnf" --protocol=tcp --host="$db_host" --port=3306 -NBe 'SELECT 1'; then
  echo "The scoped DB user was created, but TCP access to $db_host:3306 failed." >&2
  echo "Keep /etc/ttyx/game-db.env and check MariaDB bind-address/firewall before continuing." >&2
  exit 1
fi

backup="$config.bak.$(date +%Y%m%d%H%M%S)"
cp -a "$config" "$backup"
DB_HOST="$db_host" DB_USER="$db_user" DB_PASSWORD="$db_password" python3 - "$config" <<'PY'
import os, re, sys
path=sys.argv[1]
data=open(path,'rb').read()
host=os.environ['DB_HOST'].encode()
user=os.environ['DB_USER'].encode()
password=os.environ['DB_PASSWORD'].encode()

def set_string(name, value):
    global data
    key=name.encode()
    pattern=rb'(<string\s+name="'+re.escape(key)+rb'"\s+value=")[^"]*(")'
    data,n=re.subn(pattern,lambda m:m.group(1)+value+m.group(2),data)
    if n<1:
        raise SystemExit('Missing string setting: '+name)

for key in ('scenter-dbuser','dbuser','LOG-DB-USER','MALL-sUserID','SR-sUserID',
            'GMT-sGameUserID','GMT-sLogUserID'):
    set_string(key,user)
for key in ('scenter-dbpassword','dbpassword','LOG-DB-PSW','MALL-sPwd','SR-sPwd',
            'GMT-sGamePwd','GMT-sLogPwd'):
    set_string(key,password)

for key,db in (('MALL-ConStr','hp_mall_head'),('SR-MYSQL-ConStr','hp_game_head'),
               ('GMT-sGameConStr','hp_gm_head'),('GMT-sLogConStr','hp_log_head')):
    value=(b'DRIVER={MySQL ODBC 5.1 Driver}; SERVER='+host+b'; DATABASE='+db.encode()+
           b'; USER='+user+b'; PASSWORD='+password+b';Option=67108864;')
    set_string(key,value)

for key in ('SC-IP','RobotLoginIP','MALL-IP','ST-IP','SR-IP','GMT-IP'):
    set_string(key,b'127.0.0.1')

tmp=path+'.new'
open(tmp,'wb').write(data)
st=os.stat(path)
os.chmod(tmp,st.st_mode & 0o777)
os.chown(tmp,st.st_uid,st.st_gid)
os.replace(tmp,path)
PY

echo "Core DB settings updated and backed up to $backup."
echo "TCP check passed for $db_host:3306 as $db_user."
echo "The hp_mall_head schema is an empty placeholder; in-game mall features may still need their original tables."
