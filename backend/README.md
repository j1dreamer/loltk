# Linux HTTP and account services

This PHP 8.3/PDO service is a provisional replacement for the supplied PHP 5 `account_server.php` route with a local account store and synchronizes a generated game password into `hp_account_head.t_mall_account`. It implements observed route names: `rand_request`, `request_regist`, `regist`, `login`, `session_check`, and `modify_pwd`.

The historical PHP wrapper delegated account operations to an external OpenID system and called a missing `update_password_to_db_gmc` function. This service is a clean local replacement, not a proven wire-compatible port. The game account name follows the observed `user@@kt` convention. The legacy core stores an MD5 of a random game password in `t_mall_account`; modern account passwords are stored as password hashes in a private SQLite volume.

## Deploy on a VPS

The VPS needs Docker Engine with the Compose plugin, an already migrated compatible MySQL/MariaDB database, and a TLS proxy. For a first install, download and run the installer:

```sh
curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/main/backend/deploy.sh | sudo bash
```

The installer places the sanitized project in `/opt/loltk`. On first run it creates `/opt/loltk/backend/.env` from the example, stops before starting services, and prints the setup step. Configure a dedicated database account that can access only the game account database, then run:

```sh
sudoedit /opt/loltk/backend/.env
sudo bash /opt/loltk/deploy.sh
```

For updates, run `sudo bash /opt/loltk/deploy.sh`; it downloads the current public `main` branch while preserving `.env`, then rebuilds the containers. Inspect the script before running it as root.

## Manual compose run

Copy `.env.example` to `.env`, set a dedicated DB user/password, then run:

```sh
docker compose --env-file .env up -d --build
```

The web container binds only to `127.0.0.1:8088`; put the VPS TLS reverse proxy in front. Nginx disables access logging because the legacy client puts passwords in GET query strings. Do not expose this HTTP port directly to the internet. The game database must already have the legacy `t_mall_account` schema, including `ACCOUNT`, `PASSWORD`, `POINT`, `BONUS`, `CREATETIME`, and `DEVICEID`.

Compose also builds and runs the C++ bootstrap container on the private Docker network; Nginx forwards non-account routes there for server-list, health, notice, and patch responses. The public listener is bound only to host loopback at `127.0.0.1:8088`, for a TLS reverse proxy. A host database must accept connections from the Docker bridge; restrict its firewall and database grants to the Compose subnet and dedicated account. The original IPA's `/loginproxy/auth.php` URL is not compatible with this service and returns `501`; the client must be legitimately rebuilt/re-signed to use `/account_server.php` over HTTPS. Do not deploy as a playable login service until the client contract and the legacy gateway login have been verified against a controlled game instance. TLS proxy logs must omit or redact query strings because the legacy protocol sends credentials in GET parameters.
