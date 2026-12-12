#!/usr/bin/env bash
set -Eeuo pipefail

install_dir="${LOLTK_INSTALL_DIR:-/opt/loltk}"
core_dir="${install_dir}/Server"
archive_sha256="4b1fcac9ba4a8ced2793ee5192876d5feb369cc70e36687fc59ab08d773f8867"
raw_base="https://raw.githubusercontent.com/j1dreamer/loltk/29fc3b0a504bed1ba9d8bfe5a85e4ec94a9caa15/server-core"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run as root (for example, sudo bash)." >&2
  exit 1
fi
for tool in curl tar sha256sum; do
  command -v "$tool" >/dev/null 2>&1 || { echo "Missing required command: $tool" >&2; exit 1; }
done
if [[ -e "$core_dir" ]]; then
  echo "$core_dir already exists; back it up or choose a new LOLTK_INSTALL_DIR before installing." >&2
  exit 1
fi

mkdir -p "$tmp/parts"
for part in {00..15}; do
  curl --fail --location --silent --show-error \
    "${raw_base}/Server-core-public.tar.gz.part-${part}" \
    -o "$tmp/parts/part-${part}"
done
cat "$tmp"/parts/part-* > "$tmp/Server-core-public.tar.gz"
printf '%s  %s\n' "$archive_sha256" "$tmp/Server-core-public.tar.gz" | sha256sum --check

mkdir -p "$install_dir"
tar -xzf "$tmp/Server-core-public.tar.gz" -C "$install_dir"
for executable in hp_serverlog.exe hp_servermanager.exe hp_servermail.exe hp_servergateway.exe hp_serverbattle.exe; do
  [[ -f "$core_dir/bin/$executable" ]] || { echo "Archive missing $executable" >&2; exit 1; }
done

echo "Sanitized Server core extracted to $core_dir."
echo "Edit $core_dir/coreconfig.xml: connection strings and user/password values are placeholders."
echo "This does not install ODBC/VC++ components, migrate databases, or start the game service."
echo "After private DB/ODBC configuration, run: sudo bash ${install_dir}/wine-compat/install-linux.sh"
