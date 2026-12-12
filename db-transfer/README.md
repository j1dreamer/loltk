# Private database transfer kit

The database bundle is encrypted with OpenPGP AES-256. The decryption key is provided separately in the user's ChatGPT conversation and is not stored in this public repository. Keep decrypted data and SQL dumps out of GitHub.

Encrypted artifact SHA-256:

`069e624072a8bb6eeba8911b2b698c2f4605e874059d58cb7eb79500330ce47d`

On the VPS:

```sh
sudo install -d -m 0700 /opt/loltk/db-recovery-kit
sudo curl -fsSL 'https://raw.githubusercontent.com/j1dreamer/loltk/db-transfer-20261212/db-transfer/loltk-db-recovery-kit.tar.gz.gpg' -o /opt/loltk/db-recovery-kit/kit.tar.gz.gpg
echo '069e624072a8bb6eeba8911b2b698c2f4605e874059d58cb7eb79500330ce47d  /opt/loltk/db-recovery-kit/kit.tar.gz.gpg' | sha256sum -c -
read -rsp 'Decryption key: ' DB_KEY; echo
printf '%s\n' "$DB_KEY" | sudo gpg --batch --yes --pinentry-mode loopback --passphrase-fd 0 --output /opt/loltk/db-recovery-kit/kit.tar.gz --decrypt /opt/loltk/db-recovery-kit/kit.tar.gz.gpg
unset DB_KEY
sudo tar -xzf /opt/loltk/db-recovery-kit/kit.tar.gz -C /opt/loltk/db-recovery-kit
sudo bash /opt/loltk/db-recovery-kit/mysql55-export.sh /opt/loltk/db-recovery-kit/mysql-5.5.20-datadir.tar.gz
```

The export script starts a temporary MySQL 5.5.62 container with networking disabled. It writes a compressed logical dump to `/opt/loltk/db-recovery/game-databases.sql.gz`; it does not import into MariaDB. Inspect errors/logs and the dump before importing.
