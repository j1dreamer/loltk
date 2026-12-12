#!/usr/bin/env bash
set -Eeuo pipefail

# Convert the supplied MySQL 5.5.20 datadir into a logical SQL dump using an
# isolated, temporary MySQL 5.5.62 container. No TCP ports are published.
archive="${1:-/opt/loltk/mysql-5.5.20-datadir.tar.gz}"
recovery_dir="/opt/loltk/db-recovery"
datadir="$recovery_dir/data"
container="loltk-mysql55-recovery"
image="mysql:5.5.62"
output="$recovery_dir/game-databases.sql.gz"
expected_sha="02dc725c4c2266616453df5d7ad88684de907297470d39dc00e1ad06ad576983"

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run as root: sudo bash $0 [archive-path]" >&2
  exit 1
fi
for bin in docker tar sha256sum gzip; do
  command -v "$bin" >/dev/null 2>&1 || { echo "Missing dependency: $bin" >&2; exit 1; }
done
[[ -f "$archive" ]] || { echo "Missing archive: $archive" >&2; exit 1; }
[[ ! -e "$datadir" ]] || { echo "Refusing to overwrite existing $datadir; move it aside first." >&2; exit 1; }
if docker container inspect "$container" >/dev/null 2>&1; then
  echo "Container $container already exists; inspect or remove it before retrying." >&2
  exit 1
fi

actual_sha="$(sha256sum "$archive" | awk '{print $1}')"
if [[ "$actual_sha" != "$expected_sha" ]]; then
  echo "Archive SHA-256 mismatch: $actual_sha" >&2
  exit 1
fi

install -d -m 0750 "$recovery_dir"
tar -xzf "$archive" -C "$recovery_dir"
[[ -d "$datadir/mysql" && -f "$datadir/ibdata1" ]] || {
  echo "Archive does not contain the expected MySQL datadir." >&2
  exit 1
}

echo "Pulling isolated conversion image $image..."
docker pull "$image"
echo "Starting the copied datadir with networking disabled..."
docker run -d --name "$container" --network none \
  -v "$datadir:/var/lib/mysql" \
  "$image" --skip-grant-tables --skip-networking >/dev/null

ready=0
for _ in $(seq 1 60); do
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
  echo "Legacy MySQL did not become ready. Container logs follow; the container is retained for inspection." >&2
  docker logs "$container" >&2 || true
  exit 1
fi

echo "Exporting the four bundled game schemas..."
docker exec "$container" mysqldump -uroot --single-transaction \
  --routines --triggers --events --databases \
  hp_account_head hp_game_head hp_log_head hp_gm_head \
  | gzip -1 > "$output"
gzip -t "$output"
chmod 0600 "$output"
docker rm -f "$container" >/dev/null

echo "SQL dump created: $output"
echo "SHA-256: $(sha256sum "$output" | awk '{print $1}')"
echo "This script does not import the dump into MariaDB. Review and import it separately."
