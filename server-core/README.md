# Sanitized game server core

This archive contains the Windows game server binaries supplied for the user's Linux/Wine deployment. It is split into binary parts for repository transport.

The archive's six `coreconfig.xml` files have connection-string, username, and password values replaced with `REPLACE_ME`. Configure a private copy before starting the service. The archive does not include the MySQL data directory or a complete SQL dump.

## Install on the VPS

The installer downloads all parts, verifies the SHA-256 checksum, and extracts to `/opt/loltk/Server`. It refuses to overwrite an existing core directory:

```sh
curl -fsSL https://raw.githubusercontent.com/j1dreamer/loltk/main/server-core/install-core.sh | sudo bash
```

Or reconstruct manually from a repository clone:

```sh
cat server-core/Server-core-public.tar.gz.part-* > /tmp/Server-core-public.tar.gz
echo '4b1fcac9ba4a8ced2793ee5192876d5feb369cc70e36687fc59ab08d773f8867  /tmp/Server-core-public.tar.gz' | sha256sum -c -
sudo tar -xzf /tmp/Server-core-public.tar.gz -C /opt/loltk
```

Then edit `/opt/loltk/Server/coreconfig.xml` with private database and ODBC settings before enabling `ttyx-wine-core.service`. Do not put real credentials in this public repository.
