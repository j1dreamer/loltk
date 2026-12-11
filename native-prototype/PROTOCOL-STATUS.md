# Client and server compatibility status

This note records observations from the supplied iOS client and extracted server package. It does not describe a complete protocol implementation.

## Observed HTTP routes

The iOS executable contains format strings for:

- `account_server.php?type=rand_request&centerType=...`
- `account_server.php?type=regist&user=...&pwd=...&centerType=...`
- `account_server.php?type=login&user=...&pwd=...&centerType=...&pushId=...`
- `account_server.php?type=modify_pwd&user=...&pwd=...&newpwd=...&centerType=...`
- a server-list URL key named `SERVERLIST_URL`
- the legacy server-list fields `ucloginproxy`, `noticeUrl`, and `patchproxy`

The extracted PHP `account_server.php` delegates these actions to an external OpenID service. After `session_check`, it calls `update_password_to_db_gmc`, but that function is absent from the supplied PHP files. The wrapper is therefore not a self-contained account service. Reproducing those URL names alone is not sufficient to authenticate a client.

The C++ HTTP bootstrap serves health, server-list XML, notice text, and an empty patch manifest. When run alone it returns `501` on account paths. The Docker Compose stack adds a provisional PHP replacement for the account wrapper and routes both `/account_server.php` and the observed legacy `/loginproxy/auth.php` path to it. That handler matches the observed query names and response shape, but it is not yet verified end-to-end against the client and game gateway.

## Observed game-gateway messages

The supplied iOS executable and Windows gateway contain matching message-name strings for parts of a login flow, including:

- client/gateway: `GMC2GW_PLAYER_CONNECT`, `GMC2GW_PLAYER_LOGIN`
- gateway/client: `GMGW2C_PLAYER_CONNECT`, `GMM2C_PLAYER_LOGIN`
- client/server manager: `GM2S_SELECT_PLAYER`

The supplied client and gateway configs both set `SGW-NetEncrypt=0` for this build. That is only one encryption setting; the packet framing, message IDs, field layout, handshake, version checks, and persistent state rules remain unknown.

## Why gameplay is not implemented

The supplied game core consists of PE32 Windows executables and proprietary DLLs. No matching native source, protocol specification, or reproducible build files were found. The client executable is also platform-specific and contains a hardcoded legacy authentication URL. A native Linux gateway must be implemented from source or from a sufficiently complete, owner-authorized protocol capture; neither is in this public repository.

## Evidence needed for the next milestone

Provide one of the following from the owner-controlled original environment:

1. matching source and build instructions for gateway/server-manager/battle services and their networking library; or
2. a protocol document or packet capture covering client connect, login, server selection, character list/create, save/reload, and one PvE action, plus any version/encryption keys needed to interpret it.

Captures and database files may contain account credentials, tokens, IP addresses, or player records. Redact them before sharing, and do not commit them to this public repository. A modified iOS build will also need a valid re-signing path after the endpoint is changed.

Until that evidence exists, this repository must not be described as a playable server. The checked-in route service is an HTTP bootstrap component only.
