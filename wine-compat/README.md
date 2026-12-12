# Run the Windows core on a Linux VPS

This runs the supplied Windows PE32 programs under Wine. It is a compatibility runner, not a native Linux port. The server binaries, database files and ODBC installer stay private and are not in GitHub.

## Before installing the service

Use a Debian or Ubuntu VPS with 32-bit Wine, `wineserver`, `xvfb-run`, unixODBC, `curl`, `xz-utils` and systemd installed. On Debian/Ubuntu, package names commonly include `wine`, `wine32:i386`, `xvfb`, `unixodbc` and `xz-utils`; enable the i386 architecture before installing the 32-bit packages. The exact packages vary by distro release. The original package supplies the VC++ 2010 x86 runtime and MySQL Connector/ODBC 5.1 installer. A compatible MySQL/MariaDB instance with the game schemas is also required.

The archive has a MySQL 5.5-era data directory with MyISAM files, but no MySQL server binary or complete SQL dump. Do not copy this directory over a modern MariaDB data directory. Migrate a backup using a compatible old MySQL instance, export SQL, import it into the target database, then verify the schemas and tables before starting the game.

## Copy and configure the private core

1. Copy the extracted `Server/` folder from your archive to `/opt/loltk/Server`. Keep it out of the public Git repository.
2. Edit `/opt/loltk/Server/coreconfig.xml`. Replace the weak example database credentials, make internal service addresses consistent with the VPS, and keep only the configured gateway port reachable by clients. The sample gateway port is `8902`; confirm the value in your edited config.
3. Configure the ODBC connection settings for the migrated database. The archive's ODBC registration file points at localhost with the old sample credentials; edit a private copy before importing it into Wine.

The runner synchronizes `coreconfig.xml` into each component directory at startup. It does not rewrite addresses, DB names or credentials.

## Install Wine components and systemd unit

After the core directory exists and the Wine packages are installed, run:

```sh
sudo bash /opt/loltk/wine-compat/install-linux.sh
```

This creates a restricted `ttyx` service account, installs `/etc/ttyx/wine-core.env` and the systemd unit, and gives the service account ownership of `/opt/loltk/Server`. It checks that the five expected executables and component folders exist before changing ownership.

The helper downloads and installs the Microsoft VC++ 2010 x86 redistributable directly, then installs the supplied MySQL Connector/ODBC 5.1.5 driver into the service account's Wine prefix:

```sh
curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/wine-compat/install-odbc-driver-v3.sh | sudo bash
```

The ODBC installer reconstructs the supplied 32-bit MySQL Connector/ODBC 5.1.5 MSI and verifies its SHA-256. The script installs it into the `ttyx` Wine prefix and checks that its driver DLL is present. It avoids the stale VC++ checksum in old Winetricks catalogs. If `servermail.log` or `servermanager.log` reports `unimplemented function odbc32.dll.SQLConnectA`, install the Windows ODBC manager and set its Wine DLL override:

```sh
curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/wine-compat/install-odbc-manager.sh | sudo bash
```

The helper installs MDAC 2.8 into the existing prefix and restarts the core service. The example `.reg` file contains old root
credentials and should not be imported as-is.

After the game schemas and stored routines are present, configure a scoped
database user and update the Linux host's DB address in the core config:

```sh
curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/wine-compat/configure-core-db.sh | sudo bash
```

This creates an empty `hp_mall_head` placeholder because the supplied source
has no mall schema; shop features may need their original tables. It keeps the
MariaDB listener on the private Docker bridge address `172.17.0.1`.

Register the Windows ODBC driver and DSNs used by the core in its Wine prefix:

```sh
curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/wine-compat/configure-wine-odbc-dsns-v3.sh | sudo bash
```

This reads the private DB credentials from `/etc/ttyx/game-db.env`, writes the
five schema DSNs as both user and system entries in the ttyx Wine registry, then explicitly verifies the system DSN catalog, and restarts the core.

Before troubleshooting the game client, run the read-only Wine/ODBC smoke test:

```sh
curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/wine-compat/test-wine-odbc-v2.sh | sudo bash
```

It checks the driver/DSN registry, opens all five schema DSNs through
MDAC/ODBC, runs `SELECT 1` on each, and confirms `hp_game_head.t_guild` exists.
It requires a PASS marker and prints sanitized diagnostics if the Windows Script
Host or ODBC connection exits without one. The test does not modify the database.

Review `/etc/ttyx/wine-core.env`, then start the service:

```sh
sudo systemctl enable --now ttyx-wine-core.service
sudo journalctl -u ttyx-wine-core.service -f
```

The runner starts log, manager, mail, gateway and battle in the original launcher order. If a process exits, systemd stops the group and restarts it. Check the per-component logs under `/var/log/ttyx-wine/`.

## Repair the Linux table-name mismatch

The recovered Windows database uses lowercase table files, while the Windows game
core issues uppercase names such as `T_PLAYER` and `T_MAIL_WEB`. MariaDB on
Linux treats those names as different tables, which produces error 1146 even
when the lowercase source table exists.

After importing the four game schemas and routines, installing the core, and
installing the Wine ODBC driver, run this single repair pass:

```sh
curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/wine-compat/repair-linux-core-deploy.sh | sudo bash
```

It checks the account table and key login/player procedures before stopping
the service. It then adds mergeable uppercase views for lowercase source tables
without changing their data, rotates the game DB password, updates the private
core configuration and Wine ODBC DSNs, and starts the service. It refuses
case-colliding uppercase base tables or views that point somewhere else.

This verifies the database-name compatibility, checks the newly started gateway
listener, and scans fresh manager/mail logs for table/column errors. A listening
gateway still does not prove that the mobile client can authenticate and enter
a game session. Keep diagnostic output private and redact any database
connection details before sharing logs.

## Before connecting a client

- Confirm the gateway starts and listens on the port configured in `coreconfig.xml`.
- Configure host firewall rules for the gateway port only. Keep MySQL and GM/admin services private.
- Set the same public address and gateway port in the HTTP server-list configuration.
- The IPA contains a hardcoded legacy server URL. It must be rebuilt/re-signed to point at your HTTPS host before it can use this server.
- The account API and legacy gateway login are still provisional and require an end-to-end login check.

This repository does not include the iOS signing certificate, Android signing key, or native source for the proprietary game protocol. Do not describe the setup as playable until the client logs in and enters a game session successfully.
