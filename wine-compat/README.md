# Optional Linux run path for the supplied Windows core

This is a **Wine compatibility runner**, not a native port. It starts the five supplied PE32 server programs in the same order as the Windows launcher: log, manager, mail, gateway, battle. The original extracted package remains outside Git.

## Dependencies still required on the VPS

- 32-bit Wine and `wineserver`
- `xvfb-run` for the core's Windows GUI imports on a headless Linux host
- Microsoft Visual C++ 2010 x86 runtime (`MSVCR100.dll`/`MSVCP100.dll`)
- the supplied 32-bit MySQL Connector/ODBC 5.1 MSI installed into the Wine prefix
- a compatible MySQL/MariaDB server with all required databases and tables

On a Debian/Ubuntu VPS, install Wine with 32-bit support, Xvfb, `winetricks`, MariaDB and unixODBC from the distribution's trusted package repositories. Create a dedicated Wine prefix, install the x86 VC++ 2010 runtime with `winetricks vcrun2010`, and install the supplied Connector/ODBC MSI into that same prefix with Wine's `msiexec`. The exact Wine/ODBC setup must be validated on the target distro before opening the gateway port.

The Cloud VM cannot install system packages: `dpkg --add-architecture i386` fails with a permission error. Wine, the ODBC driver and a live game-core startup could not be verified in this environment.

## Prepare a private working copy

Do not run the original archive in place. Create a private writable copy of its `Server/` directory on the VPS, for example at `/opt/ttyx/Server`, then set `CORE_ROOT` in `/etc/ttyx/wine-core.env`. Install the provided ODBC MSI into the dedicated Wine prefix and configure its ODBC driver/DSN to match the game database names.

Before startup, edit the private `Server/coreconfig.xml` and ODBC settings for the VPS. The supplied defaults contain weak database credentials and VirtualBox-only internal addresses (`10.0.2.2`). Use a dedicated database user, set internal service addresses to loopback, and expose only the client gateway port. This runner copies `coreconfig.xml` into each component directory but does not rewrite credentials or network addresses.

The archived `mysql/data` is a MySQL 5.5-era data directory containing player/account records. Do not copy it over a new MariaDB data directory or publish it. Migrate it on a backup copy with a compatible MySQL/MariaDB upgrade path, then verify that all expected databases and tables exist. The archive does not include a MySQL server executable or a complete SQL dump.

## Run

Install the example unit as `/etc/systemd/system/ttyx-wine-core.service`, create `/etc/ttyx/wine-core.env` from `core.env.example`, and make the private server copy, Wine prefix and log directory writable by the `ttyx` service account. Then:

```sh
sudo systemctl daemon-reload
sudo systemctl enable --now ttyx-wine-core.service
sudo journalctl -u ttyx-wine-core.service -f
```

The runner starts `hp_serverlog.exe`, `hp_servermanager.exe`, `hp_servermail.exe`, `hp_servergateway.exe`, and `hp_serverbattle.exe`; if any process exits, systemd restarts the group. It does not start the database, PHP web/GM panel, login proxy, or the C++ HTTP bootstrap service.

## Remaining compatibility blockers

- The archive contains only Windows core binaries, not the source needed for a native Linux port.
- The legacy web/account code is PHP 5 and delegates sign-in to a removed external OpenID service; it cannot be treated as a working local login implementation.
- The supplied iOS executable has a hardcoded legacy auth URL and requires a legitimate rebuild/re-sign path to point at a replacement endpoint.
- No end-to-end launch or client login has been verified. Do not expose the GM panel or MySQL to the public internet.
