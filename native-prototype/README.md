# Native Linux discovery scaffold

This C++20 service runs natively on Linux and provides only:

- `GET /healthz`
- `GET /serverlist.xml` in the legacy XML shape
- `GET /server_list` as an alias based on the legacy publisher route name
- `GET /account_server.php` route detection, returning an explicit not-implemented response

It is **not a game server**. It has no authentication, account creation, character storage, gateway packet protocol, battle simulation, or GM functions. The proprietary Windows core and its wire protocol remain unavailable in source form.

Set `GAME_HOST` to a DNS name or IP and optionally set `GAME_PORT`, `LISTEN_ADDR`, and `HTTP_PORT`. The service binds to `127.0.0.1` by default; put a TLS reverse proxy in front of it. The scaffold emits server-list XML for route integration experiments only; it does not make the closed client protocol compatible. For offline generation, set `PRINT_SERVERLIST=1` and run the binary; it prints the XML and exits without binding a socket.

Build on Linux with a C++20 compiler: `./build.sh`

For a local route check: `GAME_HOST=game.example.net PRINT_SERVERLIST=1 ./ttyx-route-scaffold`. To run behind a proxy, copy `route.env.example` to `/etc/ttyx/route.env`, install the example systemd unit, and configure the proxy to forward to `127.0.0.1:8080`.

The generated server list points to HTTPS notice/login/patch URLs. Those endpoints must be supplied by an actual compatible service/reverse proxy before using the list in a client. The current scaffold only implements health, server list, and a deliberate not-implemented account response.

The account endpoint intentionally responds with an explicit not-implemented error. The archived PHP implementation delegated account operations to an external OpenID service and then called DB logic not reproducible from available schema alone. Do not expose this scaffold publicly as a usable login service.

Client evidence recovered from the supplied iOS executable includes relative `account_server.php` operations (`rand_request`, `regist`, `login`, `modify_pwd`), the `SERVERLIST_URL` key, and a hardcoded legacy auth URL. These strings establish route names only, not full request/response or game-gateway compatibility. The client binary will need a legitimate rebuild/re-sign path to change hardcoded URLs.
