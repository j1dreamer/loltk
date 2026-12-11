# TTYXServer Linux route scaffold

This is a sanitized local repository containing a native Linux HTTP route scaffold.
It does not include the closed game core, APK/IPA, player databases, logs, or vendor credentials.

## Platform requirement

The supplied game core is a set of Windows PE32 executables with no matching source tree.
This repository does not port or run that core. It only builds the discovery HTTP scaffold natively on Linux.

## Required before deployment

1. Build and install the discovery scaffold on a Linux VPS with a C++20 compiler.
2. Set `GAME_HOST` to the public DNS name and keep the HTTP listener on loopback.
3. Put a TLS reverse proxy in front of the HTTP listener.
4. Do not point real clients at this scaffold as a playable server: login/auth routes return 501 and there is no TCP game gateway.
5. Porting gameplay requires the native source for the supplied Windows core or a protocol specification/owner-authorized packet capture.

`native-prototype/` is a C++20 HTTP bootstrap service only. It serves health, server-list XML, notice text, and an empty patch manifest. It does not implement the proprietary game protocol. See `native-prototype/PROTOCOL-STATUS.md` for evidence and the missing inputs for a clean-room gateway.

`native-prototype/install-linux.sh` installs only this route scaffold as a systemd service. It does not install the closed-source game core.

`wine-compat/` is an optional Linux-hosted compatibility runner for the supplied Windows PE32 core. It is not a native port and is not verified in this VM; Wine, the VC++ 2010 runtime, MySQL ODBC 5.1, and a compatible database are still required.

## Current validation status

The C++20 bootstrap service compiles on this Linux VM. The managed runtime denies `socket()` with `Operation not permitted`, so no live HTTP listener or client connection can be verified here. The supplied server binaries are Windows PE32 files without matching source or a protocol specification; they are not included in this public repository and cannot be run natively on Linux from available source.
