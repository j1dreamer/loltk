# Linux HTTP and account services

This PHP 8.3/PDO service is a provisional replacement for the supplied PHP 5 `account_server.php` route with a local account store and synchronizes a generated game password into `hp_account_head.t_mall_account`. It implements observed route names: `rand_request`, `request_regist`, `regist`, `login`, `session_check`, and `modify_pwd`.

The server-selection `/login_query.php` endpoint accepts `sid`, `userId`, and `centerType` from a session issued by the local `rand_request` flow, checks the stored session and account, then returns the game account/password shape observed in the supplied legacy PHP helper. It does not validate third-party OpenID/platform tokens such as the old `iiapple` provider; those require that provider's valid service credentials or a client flow using the local session.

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

Compose also builds and runs the C++ bootstrap container on the private Docker network; Nginx forwards `/server_apk.xml` to its server-list response, and forwards other non-account routes for notice and patch responses. `/account_server.php`, `/loginproxy/auth.php`, and `/gateway/auth.php` reach the local compatibility handler. The supplied IPA's server-list URL and hardcoded auth URL can be patched to the VPS IP (`103.232.122.74`) for this deployment; the server-list XML advertises `GAME_HOST` as the raw game endpoint while HTTP notice/auth/patch routes remain on `PUBLIC_BASE_URL` (`https://loltk.teck.io.vn`). The domain remains available for the GM web interface. This split only makes the client use the requested IP for its game endpoint: the Linux HTTP scaffold is not itself a game gateway, and auth/gameplay require the matching legacy account handler and game core to be running. The patched IPA still needs a valid signing identity before installation. A host database must accept connections from the Docker bridge; restrict its firewall and database grants to the Compose subnet and dedicated account. The account response contract is based on the extracted PHP adapter and observed client route names; verify it and the legacy gateway login against a controlled game instance before treating this as playable. TLS proxy logs must omit or redact query strings because the legacy protocol sends credentials in GET parameters.
