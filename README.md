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
4. Do not point real clients at this scaffold as a playable server: account route returns 501 and there is no TCP game gateway.
5. Porting gameplay requires the native source/protocol documentation for the supplied Windows core.

`native-prototype/` is a C++20 HTTP route scaffold only, based on observed client strings. It does not implement the proprietary game protocol. It builds natively on Linux, but does not make the clients playable.

`native-prototype/install-linux.sh` installs only this route scaffold as a systemd service. It does not install the closed-source game core.

## Current validation status

The C++20 scaffold compiles on this Linux VM and its offline XML output parses. The managed runtime denies `socket()` with `Operation not permitted`, so no live HTTP listener or client connection can be verified here. The Windows game core is not present in this repository scaffold and cannot be run natively on Linux from these files.
