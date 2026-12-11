#!/usr/bin/env bash
set -Eeuo pipefail

install_dir="${LOLTK_INSTALL_DIR:-/opt/loltk}"
repo="https://github.com/j1dreamer/loltk.git"
branch="main"
archive="https://codeload.github.com/j1dreamer/loltk/tar.gz/refs/heads/${branch}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run as root (for example, sudo bash) to install under ${install_dir}." >&2
  exit 1
fi
for tool in curl tar; do
  command -v "$tool" >/dev/null 2>&1 || { echo "Missing required command: $tool" >&2; exit 1; }
done
if ! docker compose version >/dev/null 2>&1; then
  echo "Docker Engine and its Compose plugin are required. Install them, then rerun this script." >&2
  exit 1
fi

curl --fail --location --silent --show-error "$archive" -o "$tmp/source.tar.gz"
mkdir "$tmp/source"
tar -xzf "$tmp/source.tar.gz" -C "$tmp/source" --strip-components=1

mkdir -p "$install_dir"
if [[ -f "$install_dir/backend/.env" ]]; then
  cp "$install_dir/backend/.env" "$tmp/backend.env"
fi
cp -a "$tmp/source/." "$install_dir/"
if [[ -f "$tmp/backend.env" ]]; then
  install -m 0600 "$tmp/backend.env" "$install_dir/backend/.env"
elif [[ -f "$install_dir/backend/.env.example" ]]; then
  install -m 0600 "$install_dir/backend/.env.example" "$install_dir/backend/.env"
  echo "Created ${install_dir}/backend/.env. Edit database credentials and PUBLIC_BASE_URL, then rerun:"
  echo "  sudoedit ${install_dir}/backend/.env"
  echo "  sudo ${install_dir}/deploy.sh"
  exit 0
fi

if grep -Eq 'replace-with|example\.net' "$install_dir/backend/.env"; then
  echo "Set all placeholder values in ${install_dir}/backend/.env before deployment." >&2
  exit 1
fi

cd "$install_dir/backend"
docker compose --env-file .env up -d --build
echo "HTTP services deployed. Local health check:"
curl --fail --silent --show-error http://127.0.0.1:8088/healthz
