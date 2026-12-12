#!/usr/bin/env bash
set -Eeuo pipefail

repo_raw="https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/db-recovery"
encrypted_sha="069e624072a8bb6eeba8911b2b698c2f4605e874059d58cb7eb79500330ce47d"
kit_sha="8ce6d700ebbc360d7ad341ee961eaabfa24adc3023d0ead70f1889331807f4d0"
base="/opt/loltk"
work="$base/db-recovery-transfer"
encrypted="$work/loltk-db-recovery-kit.tar.gz.gpg"
plain="$work/loltk-db-recovery-kit.tar.gz"
kit="$base/db-recovery-kit"

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run as root: curl -fsSL $repo_raw/recover-and-import.sh | sudo bash" >&2
  exit 1
fi
for bin in curl sha256sum gpg tar docker; do
  command -v "$bin" >/dev/null 2>&1 || { echo "Missing dependency: $bin" >&2; exit 1; }
done
docker compose version >/dev/null 2>&1 || { echo "Docker Compose v2 is required." >&2; exit 1; }
[[ ! -e "$kit" ]] || { echo "Refusing to overwrite $kit; move it aside before retrying." >&2; exit 1; }

install -d -m 0700 "$work" "$work/gnupg" "$kit"
trap 'unset passphrase 2>/dev/null || true' EXIT
echo "Downloading encrypted recovery bundle..."
curl --fail --location --silent --show-error "$repo_raw/loltk-db-recovery-kit.tar.gz.gpg" -o "$encrypted"
printf '%s  %s\n' "$encrypted_sha" "$encrypted" | sha256sum -c -

read -r -s -p 'Paste the private decryption key from this chat: ' passphrase </dev/tty
printf '\n'
if ! printf '%s' "$passphrase" | gpg --homedir "$work/gnupg" --batch --yes --pinentry-mode loopback \
    --passphrase-fd 0 --output "$plain" --decrypt "$encrypted"; then
  unset passphrase
  echo "Could not decrypt the bundle. No database changes were made." >&2
  exit 1
fi
unset passphrase
chmod 0600 "$plain"
printf '%s  %s\n' "$kit_sha" "$plain" | sha256sum -c -
tar -xzf "$plain" -C "$kit"
chmod -R go-rwx "$kit"
rm -f "$plain"

# Refresh scripts: the data bundle predates the latest guarded importer.
curl --fail --location --silent --show-error "$repo_raw/mysql55-export.sh" -o "$kit/mysql55-export.sh"
curl --fail --location --silent --show-error "$repo_raw/import-game-databases.sh" -o "$kit/import-game-databases.sh"
chmod 0600 "$kit/mysql55-export.sh" "$kit/import-game-databases.sh"

if ! command -v mariadb >/dev/null 2>&1; then
  echo "Installing the MariaDB client needed for a local-socket import..."
  apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y mariadb-client
fi

bash "$kit/mysql55-export.sh" "$kit/mysql-5.5.20-datadir.tar.gz"
bash "$kit/import-game-databases.sh"
echo "Database conversion/import steps finished. This does not verify a playable game session."
