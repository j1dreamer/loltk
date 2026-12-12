# Recover the game stored routines

The public encrypted XZ datadir bundle contains the source MySQL 5.5 system
routine table, InnoDB tablespace, and the four game schemas. The decryption
key is provided in the private chat; it is not stored in this repository.

Run on the VPS:

```sh
curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/db-recovery/restore-game-routines.sh | sudo bash
```

The script uses a network-isolated MySQL 5.5.62 container to export routines.
It refuses to overwrite existing routines and writes only stored routines to
the already imported game schemas. It does not re-import or replace tables.
