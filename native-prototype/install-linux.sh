#!/usr/bin/env bash
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run as root on the Linux VPS." >&2
  exit 1
fi

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
env_file="/etc/ttyx/route.env"
if [[ ! -f "$env_file" ]]; then
  echo "Create $env_file from route.env.example and set GAME_HOST first." >&2
  exit 1
fi

# shellcheck disable=SC1090
set -a
source "$env_file"
set +a
if [[ -z "${GAME_HOST:-}" ]]; then
  echo "GAME_HOST is required in $env_file." >&2
  exit 1
fi

"$script_dir/build.sh"
getent passwd ttyx >/dev/null || useradd --system --home-dir /nonexistent --shell /usr/sbin/nologin ttyx
install -d -o root -g root -m 0755 /opt/ttyx
install -d -o root -g root -m 0755 /opt/ttyx/www
install -o root -g root -m 0755 "$script_dir/ttyx-route-scaffold" /opt/ttyx/ttyx-route-scaffold
install -o root -g root -m 0644 "$script_dir/www/notice.txt" /opt/ttyx/www/notice.txt
install -o root -g root -m 0644 "$script_dir/www/patch.xml" /opt/ttyx/www/patch.xml
install -o root -g root -m 0644 "$script_dir/ttyx-route-scaffold.service.example" /etc/systemd/system/ttyx-route-scaffold.service
systemctl daemon-reload
systemctl enable --now ttyx-route-scaffold.service
systemctl --no-pager --full status ttyx-route-scaffold.service
