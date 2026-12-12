# Recover and import the game databases

This branch contains scripts only. The original database archive is not committed
because it contains database records. Keep the archive private.

The package contains a MySQL 5.5.20 datadir. Convert a copy in an isolated
network-disabled MySQL 5.5.62 container; do not copy its files into the live
MariaDB datadir.

On the VPS, transfer the archive to
`/opt/loltk/mysql-5.5.20-datadir.tar.gz`, then run:

```sh
sudo bash <(curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/db-recovery/mysql55-export.sh)
```

The exporter verifies the SHA-256 and writes
`/opt/loltk/db-recovery/game-databases.sql.gz`. It does not alter MariaDB.

Install the MariaDB client if needed:

```sh
sudo apt-get update && sudo apt-get install -y mariadb-client
```

Then import the dump:

```sh
curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/db-recovery/import-game-databases.sh | sudo bash
```

The importer checks for existing schemas, asks for the exact confirmation
`IMPORT GAME DATA`, then imports through the local MariaDB root socket. It
refuses to merge into existing schemas. The last step checks if the deployed
account API can query `hp_account_head.t_mall_account`.

A successful import is only DB recovery. It does not prove game login or a
playable session; the Wine game core and the client protocol still need to work.
