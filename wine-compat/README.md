# Run the Windows core on a Linux VPS

This runs the supplied Windows PE32 programs under Wine. It is a compatibility runner, not a native Linux port. The server binaries, database files and ODBC installer stay private and are not in GitHub.

## Before installing the service

Use a Debian or Ubuntu VPS with 32-bit Wine, `wineserver`, `xvfb-run`, `winetricks`, unixODBC and systemd installed. On Debian/Ubuntu, package names commonly include `wine`, `wine32:i386`, `winetricks`, `xvfb` and `unixodbc`; enable the i386 architecture before installing the 32-bit packages. The exact packages vary by distro release. The original package supplies the VC++ 2010 x86 runtime and MySQL Connector/ODBC 5.1 installer. A compatible MySQL/MariaDB instance with the game schemas is also required. The supplied `coreconfig.xml` references `hp_account_head`, `hp_game_head`, and `hp_log_head`; the PHP account API's `.env` only configures its own account-table connection and does not configure the Wine ODBC DSNs.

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

Install VC++ 2010 and the supplied ODBC MSI into the service account's Wine prefix. Substitute the actual MSI path from your private extracted files:

```sh
sudo install -d -o ttyx -g ttyx /var/lib/ttyx-wine/prefix
sudo -u ttyx env WINEPREFIX=/var/lib/ttyx-wine/prefix winetricks -q vcrun2010
sudo -u ttyx env WINEPREFIX=/var/lib/ttyx-wine/prefix wine msiexec /i /path/to/private/mysql-odbc-5.1.msi
sudo -u ttyx env WINEPREFIX=/var/lib/ttyx-wine/prefix wine regedit /S /path/to/edited/private/odbc.reg
```

Review `/etc/ttyx/wine-core.env`, then start the service:

```sh
sudo systemctl enable --now ttyx-wine-core.service
sudo journalctl -u ttyx-wine-core.service -f
```

The runner starts log, manager, mail, gateway and battle in the original launcher order. If a process exits, systemd stops the group and restarts it. Check the per-component logs under `/var/log/ttyx-wine/`.

## Before connecting a client

- Confirm the gateway starts and listens on the port configured in `coreconfig.xml`.
- Configure host firewall rules for the gateway port only. Keep MySQL and GM/admin services private.
- Set the same public address and gateway port in the HTTP server-list configuration.
- The IPA contains a hardcoded legacy server URL. It must be rebuilt/re-signed to point at your HTTPS host before it can use this server.
- The account API and legacy gateway login are still provisional and require an end-to-end login check.

This repository does not include the iOS signing certificate, Android signing key, or native source for the proprietary game protocol. Do not describe the setup as playable until the client logs in and enters a game session successfully.
