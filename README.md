# TTYXServer Linux server work

This is a sanitized repository containing a native Linux HTTP route scaffold, a tentative local account API, and an optional Wine runner for the Windows game core.
It does not include the closed game core, APK/IPA, player databases, logs, or vendor credentials.

## Platform requirement

The supplied game core is a set of Windows PE32 executables with no matching source tree.
This repository does not port or run that core. It only builds the discovery HTTP scaffold natively on Linux.

## Required before deployment

1. Install Docker Engine and Compose on a Linux VPS, then follow [`backend/README.md`](backend/README.md).
2. Prepare a compatible MySQL/MariaDB database and configure `backend/.env`.
3. Install and configure the private Windows core using [`wine-compat/README.md`](wine-compat/README.md).
4. Put a TLS reverse proxy in front of the HTTP listener and keep its access logs from recording account query strings.
5. Treat all account compatibility routes as provisional until the client contract and a full login/game session are verified.

`native-prototype/` is a C++20 HTTP bootstrap service only. It serves health, server-list XML, notice text, and an empty patch manifest. It does not implement the proprietary game protocol. See `native-prototype/PROTOCOL-STATUS.md` for evidence and the missing inputs for a clean-room gateway.

Start with [`backend/README.md`](backend/README.md) for the HTTP/API deployment command. Then follow [`wine-compat/README.md`](wine-compat/README.md) to install the private core under Wine and its systemd unit. These are separate stages because the game archive and DB files contain private binaries and player data and are intentionally excluded from GitHub.

`wine-compat/` is an optional Linux-hosted compatibility runner for the supplied Windows PE32 core. It is not a native port and is not verified in this VM; Wine, the VC++ 2010 runtime, MySQL ODBC 5.1, and a compatible database are still required.

## Current validation status

The C++20 bootstrap service compiles on this Linux VM. The managed runtime denies `socket()` with `Operation not permitted`; Docker socket access is also denied, and PHP CLI is unavailable, so containers and PHP syntax could not be validated here. The supplied server binaries are Windows PE32 files without matching source or a protocol specification; they are not included in this public repository and cannot be run natively on Linux from available source.
