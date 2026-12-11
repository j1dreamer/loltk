# Native Linux discovery scaffold

This C++20 service runs natively on Linux and provides only bootstrap routes:

- `GET /healthz`
- `GET /serverlist.xml` in the legacy XML shape
- `GET /server_list` as an alias based on the legacy publisher route name
- `GET /patch/notice.txt` and `GET /game/notice.txt` from `www/notice.txt`
- `GET /patch/patch.xml` from `www/patch.xml` (an empty manifest)
- explicit `501` responses for `account_server.php`, `loginproxy/auth.php`, and `login_query.php` when this C++ service runs standalone

It is **not a game server**. It has no authentication, account creation, character storage, gateway packet protocol, battle simulation, or GM functions. The proprietary Windows core and its wire protocol remain unavailable in source form.

Set `GAME_HOST` to a DNS name or IP and optionally set `GAME_PORT`, `LISTEN_ADDR`, `HTTP_PORT`, `PUBLIC_BASE_URL`, and `STATIC_DIR`. The service binds to `127.0.0.1` by default; put a TLS reverse proxy in front of it. The scaffold emits server-list XML and serves a no-update manifest for route-integration experiments only; it does not make the closed client protocol compatible. For offline generation, set `PRINT_SERVERLIST=1` and run the binary; it prints the XML and exits without binding a socket.

Build on Linux with a C++20 compiler: `./build.sh`

For offline XML generation: `GAME_HOST=game.example.net PRINT_SERVERLIST=1 ./ttyx-route-scaffold`. To install on a Linux VPS, set `/etc/ttyx/route.env` from `route.env.example`, then run `sudo ./install-linux.sh`. Configure the TLS proxy to forward to `127.0.0.1:8080`.

The generated server list points to HTTPS notice/login/patch URLs. In standalone mode this C++ service serves notice and patch but returns `501` for account routes, and the game port has no listener. The Docker Compose stack in `backend/` adds a provisional PHP account handler and routes both observed account paths to it; that implementation has not been end-to-end verified, so do not treat either setup as a playable game server.

The archived account implementation delegated account operations to an external OpenID service. Its `session_check` path calls a missing `update_password_to_db_gmc` function, so the working game-account synchronization contract is not present in the supplied PHP tree. `backend/account-api/` is a provisional local replacement based on observed route names and the `t_mall_account` schema; its behavior still needs verification against the client and a controlled game gateway.

Client evidence recovered from the supplied iOS executable includes relative `account_server.php` operations (`rand_request`, `regist`, `login`, `modify_pwd`), `SERVERLIST_URL`, and a hardcoded legacy auth URL. The gateway binary contains message names such as `GMGW2C_PLAYER_CONNECT`, `GMM2C_PLAYER_LOGIN`, `GMC2GW_PLAYER_CONNECT`, `GMC2GW_PLAYER_LOGIN`, and `GM2S_SELECT_PLAYER`; these are evidence of the flow, not a packet specification. The client and server binaries are Windows/iOS executables with no matching game-core source or wire documentation in the supplied tree. See `PROTOCOL-STATUS.md` for the implementation boundary and the evidence needed for a clean-room gateway.

Keep the extracted original archive, Windows binaries, database files, player data, logs, and original PHP configuration out of this public repository. Only sanitized service code and sample configuration belong here.
