#!/usr/bin/env bash
set -Eeuo pipefail

# Recover stored routines from the supplied MySQL 5.5.20 system table and
# install only routines into the already-imported MariaDB game schemas.
repo_raw="https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/db-recovery"
encrypted_sha="dea75bab231c066fe6bbed20eb05c673f4dea3b23b2cee90e9508226c5389ed8"
archive_sha="0bb77c58c8e8edc1d2cf6bb427b10bc127f4b6457227eecae6e560878139b470"
base="/opt/loltk/db-recovery-routines-full"
encrypted="$base/datadir-full.tar.xz.enc"
archive="$base/datadir-full.tar.xz"
datadir="$base/data"
sql="/opt/loltk/db-recovery/game-routines-full.sql"
container="loltk-mysql55-routines-full"
image="mysql:5.5.62"
schemas=(hp_account_head hp_game_head hp_log_head hp_gm_head)

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run as root: curl -fsSL $repo_raw/restore-game-routines.sh | sudo bash" >&2
  exit 1
fi
for bin in curl sha256sum openssl tar xz docker mariadb sed grep wc; do
  command -v "$bin" >/dev/null 2>&1 || { echo "Missing dependency: $bin" >&2; exit 1; }
done
[[ ! -e "$base" ]] || { echo "Refusing to overwrite $base; move it aside before retrying." >&2; exit 1; }
if ! mariadb --protocol=socket -uroot -NBe 'SELECT 1' >/dev/null; then
  echo "Could not connect to MariaDB as root over the local socket." >&2
  exit 1
fi
existing="$(mariadb --protocol=socket -uroot -NBe \
  "SELECT COUNT(*) FROM INFORMATION_SCHEMA.ROUTINES WHERE ROUTINE_SCHEMA IN ('hp_account_head','hp_game_head','hp_log_head','hp_gm_head')")"
if [[ "$existing" != "0" ]]; then
  echo "Refusing to overwrite existing routines in the four game schemas (found $existing)." >&2
  exit 1
fi

install -d -m 0700 "$base" "$(dirname "$sql")"
trap 'unset passphrase 2>/dev/null || true' EXIT
echo "Downloading encrypted MySQL 5.5 routine source..."
curl --fail --location --silent --show-error "$repo_raw/loltk-mysql55-routines-full-datadir.tar.xz.enc" -o "$encrypted"
printf '%s  %s\n' "$encrypted_sha" "$encrypted" | sha256sum -c -
read -r -s -p 'Paste the private decryption key from this chat: ' passphrase </dev/tty
printf '\n'
if ! printf '%s\n' "$passphrase" | openssl enc -d -aes-256-cbc -pbkdf2 -iter 600000 \
    -pass stdin -in "$encrypted" -out "$archive"; then
  unset passphrase
  echo "Could not decrypt the source. No database changes were made." >&2
  exit 1
fi
unset passphrase
chmod 0600 "$archive"
printf '%s  %s\n' "$archive_sha" "$archive" | sha256sum -c -
tar -xJf "$archive" -C "$base"
chmod -R go-rwx "$base"

echo "Starting an isolated MySQL 5.5 converter (no network access)..."
# Remove the failed converter from the previous reduced bundle, if it is still
# present. Its network is disabled and its datadir is a separate recovery copy.
if docker container inspect loltk-mysql55-routines >/dev/null 2>&1; then
  docker rm -f loltk-mysql55-routines >/dev/null
fi
if docker container inspect "$container" >/dev/null 2>&1; then
  echo "Container $container already exists; inspect it before retrying." >&2
  exit 1
fi
docker pull "$image"
docker run -d --name "$container" --network none \
  -v "$datadir:/var/lib/mysql" "$image" --skip-grant-tables --skip-networking >/dev/null
ready=0
for _ in $(seq 1 90); do
  if docker exec "$container" mysql -uroot -NBe 'SELECT 1' >/dev/null 2>&1; then
    ready=1
    break
  fi
  if [[ "$(docker inspect -f '{{.State.Running}}' "$container" 2>/dev/null || true)" != "true" ]]; then
    break
  fi
  sleep 2
done
if [[ "$ready" != "1" ]]; then
  echo "Legacy MySQL did not become ready. Container retained for inspection:" >&2
  docker logs "$container" >&2 || true
  exit 1
fi

docker exec "$container" mysql -uroot -NBe \
  "SELECT ROUTINE_SCHEMA,ROUTINE_NAME,ROUTINE_TYPE FROM INFORMATION_SCHEMA.ROUTINES WHERE ROUTINE_SCHEMA IN ('hp_account_head','hp_game_head','hp_log_head','hp_gm_head') ORDER BY ROUTINE_SCHEMA,ROUTINE_NAME" \
  > "$base/routines.list"
if [[ ! -s "$base/routines.list" ]]; then
  echo "No stored routines were found in the recovered source; live DB was not changed." >&2
  exit 1
fi
echo "Routines recovered from the source:"
cat "$base/routines.list"

docker exec "$container" mysqldump -uroot --no-data --no-create-info --skip-lock-tables \
  --routines --skip-triggers --databases "${schemas[@]}" > "$sql.raw"
if ! grep -Eqi 'PROCEDURE|FUNCTION' "$sql.raw"; then
  echo "The routine-only SQL export is empty; live DB was not changed." >&2
  exit 1
fi
# Give recovered routines a stable local definer so they do not depend on old
# accounts from the source server.
sed -E 's/DEFINER=`[^`]*`@`[^`]*`/DEFINER=`root`@`localhost`/g' "$sql.raw" > "$sql"
rm -f "$sql.raw"
chmod 0600 "$sql" "$base/routines.list"

echo "Installing only stored routines into the existing game schemas..."
mariadb --protocol=socket -uroot < "$sql"
echo "Installed routine counts:"
mariadb --protocol=socket -uroot -NBe \
  "SELECT ROUTINE_SCHEMA,COUNT(*) FROM INFORMATION_SCHEMA.ROUTINES WHERE ROUTINE_SCHEMA IN ('hp_account_head','hp_game_head','hp_log_head','hp_gm_head') GROUP BY ROUTINE_SCHEMA ORDER BY ROUTINE_SCHEMA"
docker rm -f "$container" >/dev/null
echo "Routine recovery finished. Source and routine SQL remain under /opt/loltk for review."
