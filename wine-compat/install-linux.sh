#!/usr/bin/env bash
set -Eeuo pipefail

repo_root="${LOLTK_ROOT:-/opt/loltk}"
core_root="${CORE_ROOT:-$repo_root/Server}"
env_file="/etc/ttyx/wine-core.env"
unit_file="/etc/systemd/system/ttyx-wine-core.service"

if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run as root: sudo bash ${repo_root}/wine-compat/install-linux.sh" >&2
  exit 1
fi
for bin in wine wineserver xvfb-run systemctl; do
  command -v "$bin" >/dev/null 2>&1 || { echo "Missing dependency: $bin" >&2; exit 1; }
done
for item in \
  "serverlog:hp_serverlog.exe" \
  "servermanager:hp_servermanager.exe" \
  "servermail:hp_servermail.exe" \
  "servergateway:hp_servergateway.exe" \
  "serverbattle:hp_serverbattle.exe"; do
  component="${item%%:*}"
  executable="${item##*:}"
  [[ -d "$core_root/$component" && -f "$core_root/bin/$executable" ]] || {
    echo "Missing core file: $core_root/$component or bin/$executable" >&2
    exit 1
  }
done
[[ -f "$core_root/coreconfig.xml" ]] || { echo "Missing $core_root/coreconfig.xml" >&2; exit 1; }
[[ -f "$repo_root/wine-compat/run-core.sh" && -f "$repo_root/wine-compat/ttyx-wine-core.service.example" ]] || {
  echo "Missing repository files under $repo_root; deploy the repo first." >&2
  exit 1
}

if ! getent passwd ttyx >/dev/null; then
  useradd --system --home-dir /var/lib/ttyx-wine --shell /usr/sbin/nologin --user-group ttyx
fi
install -d -o ttyx -g ttyx /var/lib/ttyx-wine /var/log/ttyx-wine
chown -R ttyx:ttyx "$core_root"
install -d -m 0750 /etc/ttyx
if [[ ! -f "$env_file" ]]; then
  install -o root -g ttyx -m 0640 "$repo_root/wine-compat/core.env.example" "$env_file"
fi
install -o root -g root -m 0644 "$repo_root/wine-compat/ttyx-wine-core.service.example" "$unit_file"
systemctl daemon-reload

echo "Installed ttyx-wine-core.service. Review $env_file and $core_root/coreconfig.xml."
echo "After configuring ODBC/DSNs and the migrated game database, start it with:"
echo "  sudo systemctl enable --now ttyx-wine-core.service"
