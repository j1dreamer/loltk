#!/usr/bin/env bash
set -Eeuo pipefail

install_dir="${LOLTK_INSTALL_DIR:-/opt/loltk}"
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
install_docker_apt() {
  if [[ "$(id -u)" -ne 0 ]]; then
    echo "Docker is missing. Run this installer as root (sudo bash) to install it." >&2
    exit 1
  fi
  if ! command -v apt-get >/dev/null 2>&1 || ! command -v apt-cache >/dev/null 2>&1; then
    echo "Automatic Docker setup supports Debian/Ubuntu only. Install Docker Engine and Compose v2 for this distro, then rerun." >&2
    exit 1
  fi
  . /etc/os-release
  case "${ID:-}" in
    debian|ubuntu) ;;
    *)
      echo "Automatic Docker setup supports Debian/Ubuntu; detected ${ID:-unknown}. Install Docker Engine and Compose v2, then rerun." >&2
      exit 1
      ;;
  esac

  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  package_has_candidate() {
    apt-cache policy "$1" 2>/dev/null | awk '/Candidate:/ { if ($2 != "(none)") found=1 } END { exit !found }'
  }
  if package_has_candidate docker.io && package_has_candidate docker-compose-v2; then
    apt-get install -y docker.io docker-compose-v2 ca-certificates curl
  else
    local arch codename keyring
    arch="$(dpkg --print-architecture)"
    codename="${VERSION_CODENAME:-}"
    if [[ -z "$codename" ]]; then
      echo "Cannot identify the Debian/Ubuntu release codename. Install Docker Engine and Compose v2 manually." >&2
      exit 1
    fi
    apt-get install -y ca-certificates curl
    keyring=/etc/apt/keyrings/docker.asc
    install -m 0755 -d /etc/apt/keyrings
    curl --fail --location --silent --show-error "https://download.docker.com/linux/${ID}/gpg" -o "$keyring"
    chmod a+r "$keyring"
    printf 'deb [arch=%s signed-by=%s] https://download.docker.com/linux/%s %s stable\n' \
      "$arch" "$keyring" "$ID" "$codename" > /etc/apt/sources.list.d/docker.list
    apt-get update
    apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  fi
}

if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
  echo "Installing Docker Engine and Compose v2..."
  install_docker_apt
fi
if command -v systemctl >/dev/null 2>&1; then
  systemctl enable --now docker
fi
if ! docker compose version >/dev/null 2>&1; then
  echo "Docker is installed but Compose v2 is unavailable. Check the package installation and rerun." >&2
  exit 1
fi
if ! docker info >/dev/null 2>&1; then
  echo "Docker is installed but the daemon is not reachable. Check: systemctl status docker" >&2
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
  echo "  sudo bash ${install_dir}/backend/deploy.sh"
  exit 0
fi

if grep -Eq 'replace-with|example\.net' "$install_dir/backend/.env"; then
  echo "Set all placeholder values in ${install_dir}/backend/.env before deployment." >&2
  exit 1
fi

cd "$install_dir/backend"
docker compose --env-file .env up -d --build
# Recreate both proxies because they may retain the old route_api container address.
docker compose --env-file .env up -d --force-recreate nginx game_http
echo "Game HTTP health check:"
curl --fail --silent --show-error http://127.0.0.1:8089/healthz
echo "Verifying the iOS extra-login route:"
extra_status="$(curl --silent --show-error --max-time 10 --output "$tmp/extra-response" --write-out '%{http_code}' --get \
  --data-urlencode '__form__=app_client' \
  --data-urlencode 'sid=smoke-invalid-session' \
  --data-urlencode 'userId=smoke' \
  --data-urlencode 'centerType=dev' \
  --data-urlencode 'version=2.4.52' \
  http://127.0.0.1:8088/login_query_extra.php)"
if [[ "$extra_status" != "200" || "$(cat "$tmp/extra-response")" != "error=2;" ]]; then
  echo "FAIL iOS extra-login route: HTTP $extra_status, unexpected handler response" >&2
  exit 1
fi
echo "PASS iOS extra-login route: request reached PHP and rejected the dummy session"

expected_http_base="$(docker compose --env-file .env config --format json | python3 -c 'import json,sys; e=json.load(sys.stdin)["services"]["route_api"]["environment"]; print(e.get("GAME_HTTP_BASE_URL") or "http://" + e["GAME_HOST"] + ":8089")')"
echo "Verifying HEAD and GET for the complete client update chain:"
EXPECTED_GAME_HTTP_BASE="$expected_http_base" bash "$install_dir/backend/verify-client-bootstrap.sh" http://127.0.0.1:8089
