# Recover and import the game databases

This branch includes scripts and an encrypted copy of the supplied MySQL 5.5.20 data directory. The decrypted DB data stays private on the VPS.

Run this on the VPS from an interactive SSH terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/db-recovery/recover-and-import.sh | sudo bash
```

The script downloads and verifies the encrypted bundle, prompts for the private decryption key, converts a copy through an isolated MySQL 5.5.62 Docker container, then asks you to type `IMPORT GAME DATA` before importing into local MariaDB. It refuses to overwrite an existing recovery directory or merge into existing game schemas.

Keep the decryption key private. The public bundle is encrypted; never put the key in this repository. The script checks whether the deployed account API can query `hp_account_head.t_mall_account`.

A successful DB import is only one prerequisite. It does not prove client login, game-core operation, or a playable session.

For MariaDB error 1130 from `account_api` (Docker host not allowed), run:

```sh
curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/db-recovery/grant-account-api.sh | sudo bash
```

This reads the configured account API user/password from the running container without printing the password, creates or updates that user at host `%`, grants only SELECT/INSERT/UPDATE/DELETE on `hp_account_head`, and retests the account table. Keep MariaDB bound to the Docker host-gateway address; do not open port 3306 publicly.
