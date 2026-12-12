# Linux HTTP and account services

This PHP 8.3/PDO service is a provisional replacement for the supplied PHP 5 `account_server.php` route with a local account store and synchronizes a generated game password into `hp_account_head.t_mall_account`. It implements observed route names: `rand_request`, `request_regist`, `regist`, `login`, `session_check`, and `modify_pwd`.

The historical PHP wrapper delegated account operations to an external OpenID system and called a missing `update_password_to_db_gmc` function. This service is a clean local replacement, not a proven wire-compatible port. The game account name follows the observed `user@@kt` convention. The legacy core stores an MD5 of a random game password in `t_mall_account`; modern account passwords are stored as password hashes in a private SQLite volume.

## Deploy on a VPS

The VPS needs Debian/Ubuntu or an existing Docker Engine with Compose v2, an already migrated compatible MySQL/MariaDB database, and a TLS proxy. On Debian/Ubuntu, the installer attempts to install Docker/Compose from the distro repository, falling back to Docker's official apt repository when the Compose package is unavailable. Other distributions must have Docker and Compose v2 installed first. The installer needs to run as root and requires systemd to start the Docker daemon.

For a first install, download and run the installer:

```sh
curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/main/backend/deploy.sh | sudo bash
```

The installer places the sanitized project in `/opt/loltk`. On first run it creates `/opt/loltk/backend/.env` from the example, stops before starting services, and prints the setup step. Configure a dedicated database account that can access only the game account database, allow the Docker host gateway to reach MySQL without exposing MySQL publicly, and then run:

```sh
sudoedit /opt/loltk/backend/.env
sudo bash /opt/loltk/backend/deploy.sh
```

For updates, run `sudo bash /opt/loltk/backend/deploy.sh`; it downloads the current public `main` branch while preserving `.env`, then rebuilds the containers. Inspect the script before running it as root.

## Manual compose run

Copy `.env.example` to `.env`, set a dedicated DB user/password, then run:

```sh
docker compose --env-file .env up -d --build
```

The web container binds only to `127.0.0.1:8088`; put the VPS TLS reverse proxy in front. Nginx disables access logging because the legacy client puts passwords in GET query strings. Do not expose this HTTP port directly to the internet. The game database must already have the legacy `t_mall_account` schema, including `ACCOUNT`, `PASSWORD`, `POINT`, `BONUS`, `CREATETIME`, and `DEVICEID`.

Compose also builds and runs the C++ bootstrap container on the private Docker network. The HTTPS admin/API ingress remains on loopback port 8088 behind Caddy. `/auth.php`, `/account_server.php`, `/loginproxy/auth.php`, `/gateway/auth.php`, and `/login_query.php` reach the account compatibility handler. The game authentication response and closed game protocol still need validation against a controlled game instance before treating this as playable.

The iOS client calls `/auth.php` with the legacy `action`, `user`, and `pass` query keys. That endpoint maps them to the account API's `type`, `user`, and `pwd` fields and defaults `centerType` to `dev`. Other calls may resolve as `/game_api/account_server.php` or `/game_api/login_query.php`. Caddy's client-route allowlist must proxy `/auth.php` and the `/game_api/` account paths to `127.0.0.1:8088`. Nginx accepts both the root and `/game_api/` forms. Keep these account requests on HTTPS because the legacy query carries account credentials.

The iOS game-list/update client uses the legacy HTTP downloader. Its direct bootstrap listener is therefore published on `GAME_HTTP_BASE_URL` (default `http://$GAME_HOST:8089`) and exposes only `/server_apk.xml`, `/patch/notice.txt`, `/patch/patch.xml`, and `/healthz`. Keep the HTTPS `PUBLIC_BASE_URL` for the admin/account side. Open TCP port 8089 at the VPS firewall/provider, deploy, then verify the **public** HTTP origin before building an IPA:

```sh
sudo bash /opt/loltk/backend/verify-client-bootstrap.sh http://103.232.122.74:8089
```

The check downloads the server list, notice, manifest, and both patch files over plain HTTP and verifies patch sizes/CRCs. It does not emulate the iOS app or validate game login.


After deployment, verify the client update chain from the VPS before rebuilding the IPA:

```sh
sudo bash /opt/loltk/backend/verify-client-update.sh https://loltk.teck.io.vn
```

The check confirms the public server list, update manifest, notice route, and both patch files against their declared sizes and CRCs. It must pass before the client attempts the update.


After deploying the update manifest and patch files, verify the public routes before rebuilding the IPA:

```sh
sudo bash /opt/loltk/backend/verify-client-update.sh https://loltk.teck.io.vn
```

The check validates the server-list XML, patch manifest, notice route, and both patch responses against their declared sizes and CRCs. Do not rebuild the IPA until this check passes.
