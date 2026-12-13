<?php
declare(strict_types=1);

ini_set('display_errors', '0');
header('Content-Type: text/plain; charset=utf-8');
header('Cache-Control: no-store, max-age=0');
header('Pragma: no-cache');

function reply(string $body, int $status = 200): never
{
    http_response_code($status);
    echo $body;
    exit;
}

function jsonReply(array $payload, int $status = 200): never
{
    http_response_code($status);
    header('Content-Type: application/json; charset=utf-8');
    $body = json_encode($payload, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE);
    if ($body === false) {
        http_response_code(500);
        echo '{"status":500,"msg":"Server error"}';
        exit;
    }
    if (!empty($GLOBALS['auth_json_response'])) {
        $path = (string)($GLOBALS['auth_request_path'] ?? '');
        $action = strtolower((string)($_GET['action'] ?? $_GET['type'] ?? ''));
        $action = preg_replace('/[^a-z0-9_-]/', '', $action) ?? '';
        $statusValue = $payload['status'] ?? 'missing';
        $statusText = is_scalar($statusValue) ? (string)$statusValue : get_debug_type($statusValue);
        $userId = $payload['userId'] ?? '';
        $sid = $payload['sid'] ?? '';
        $msg = $payload['msg'] ?? '';
        error_log(sprintf(
            'TTYX auth response path=%s action=%s status=%s keys=%s userId_len=%d sid_len=%d msg_len=%d',
            $path,
            $action,
            $statusText,
            implode(',', array_keys($payload)),
            is_string($userId) ? strlen($userId) : 0,
            is_string($sid) ? strlen($sid) : 0,
            is_string($msg) ? strlen($msg) : 0
        ));
    }
    echo $body;
    exit;
}

function errorReply(int $code, int $status = 200): never
{
    if (!empty($GLOBALS['auth_json_response'])) {
        $messages = [
            1 => 'Invalid request',
            2 => 'Invalid credentials or session',
            3 => 'Account registration failed',
            4 => 'Too many requests',
        ];
        jsonReply(['status' => $code, 'msg' => $messages[$code] ?? 'Request failed'], $status);
    }
    reply("error={$code};\n", $status);
}

function requiredEnv(string $name): string
{
    $value = getenv($name);
    if ($value === false || $value === '') {
        throw new RuntimeException('service configuration unavailable');
    }
    return $value;
}

function openAuthDb(): PDO
{
    $path = getenv('AUTH_DB_PATH') ?: '/var/lib/ttyx-auth/accounts.sqlite';
    $directory = dirname($path);
    if (!is_dir($directory) && !mkdir($directory, 0700, true) && !is_dir($directory)) {
        throw new RuntimeException('auth store unavailable');
    }
    $db = new PDO('sqlite:' . $path, null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
    $db->exec('PRAGMA journal_mode=WAL');
    $db->exec('PRAGMA busy_timeout=5000');
    $db->exec('CREATE TABLE IF NOT EXISTS auth_accounts (
        username TEXT PRIMARY KEY COLLATE NOCASE,
        password_hash TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        disabled INTEGER NOT NULL DEFAULT 0
    )');
    $db->exec('CREATE TABLE IF NOT EXISTS auth_sessions (
        token_hash TEXT PRIMARY KEY,
        username TEXT NOT NULL,
        center_type TEXT NOT NULL,
        expires_at INTEGER NOT NULL
    )');
    $db->exec('CREATE TABLE IF NOT EXISTS rate_windows (
        bucket TEXT NOT NULL,
        window_start INTEGER NOT NULL,
        hits INTEGER NOT NULL,
        PRIMARY KEY (bucket, window_start)
    )');
    return $db;
}

function rateLimit(PDO $db, string $operation): void
{
    $ip = $_SERVER['REMOTE_ADDR'] ?? 'unknown';
    $bucket = hash('sha256', $operation . "\0" . $ip);
    $window = intdiv(time(), 60) * 60;
    $db->prepare('DELETE FROM rate_windows WHERE window_start < ?')->execute([$window - 3600]);
    $db->prepare('INSERT INTO rate_windows(bucket, window_start, hits) VALUES(?, ?, 1)
        ON CONFLICT(bucket, window_start) DO UPDATE SET hits = hits + 1')->execute([$bucket, $window]);
    $stmt = $db->prepare('SELECT hits FROM rate_windows WHERE bucket = ? AND window_start = ?');
    $stmt->execute([$bucket, $window]);
    if ((int)$stmt->fetchColumn() > 20) {
        errorReply(4, 429);
    }
}

function normalizeUser(string $value): ?string
{
    $value = strtolower(trim($value));
    return preg_match('/\A[a-z0-9_.-]{3,32}\z/', $value) === 1 ? $value : null;
}

function validCenter(string $value): bool
{
    return preg_match('/\A[a-zA-Z0-9_.-]{1,40}\z/', $value) === 1;
}

function createAccount(PDO $db, string $username, string $password): bool
{
    if (strlen($password) < 6 || strlen($password) > 72) {
        return false;
    }
    try {
        $stmt = $db->prepare('INSERT INTO auth_accounts(username, password_hash, created_at) VALUES(?, ?, ?)');
        $stmt->execute([$username, password_hash($password, PASSWORD_DEFAULT), time()]);
        return true;
    } catch (PDOException $e) {
        // SQLite reports UNIQUE violations with SQLSTATE 23000 in some PDO
        // builds and the driver-specific code/message in others.
        if ((string)$e->getCode() === '23000' || str_contains($e->getMessage(), 'UNIQUE constraint failed')) {
            return false;
        }
        throw $e;
    }
}

function issueSession(PDO $db, string $username, string $center): string
{
    $center = strtolower($center);
    $token = rtrim(strtr(base64_encode(random_bytes(32)), '+/', '-_'), '=');
    $stmt = $db->prepare('INSERT INTO auth_sessions(token_hash, username, center_type, expires_at) VALUES(?, ?, ?, ?)');
    $stmt->execute([hash('sha256', $token), $username, $center, time() + 600]);
    return $token;
}

function syncGameAccount(string $username, string $pushId): array
{
    $host = requiredEnv('GAME_DB_HOST');
    $port = getenv('GAME_DB_PORT') ?: '3306';
    $database = getenv('GAME_DB_NAME') ?: 'hp_account_head';
    if (!preg_match('/\A[a-zA-Z0-9_]+\z/', $database) || !ctype_digit($port) || (int)$port < 1 || (int)$port > 65535) {
        throw new RuntimeException('game database configuration unavailable');
    }
    $dsn = "mysql:host={$host};port={$port};dbname={$database};charset=utf8mb4";
    $gameDb = new PDO($dsn, requiredEnv('GAME_DB_USER'), requiredEnv('GAME_DB_PASSWORD'), [
        PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_EMULATE_PREPARES => false,
        PDO::ATTR_TIMEOUT => 5,
    ]);
    $gameAccount = $username . '@@kt';
    $gamePassword = bin2hex(random_bytes(16));
    $sql = 'INSERT INTO t_mall_account (ACCOUNT, PASSWORD, POINT, BONUS, CREATETIME, DEVICEID)
            VALUES (?, ?, 0, 0, NOW(), ?)
            ON DUPLICATE KEY UPDATE PASSWORD = VALUES(PASSWORD), DEVICEID = VALUES(DEVICEID)';
    $stmt = $gameDb->prepare($sql);
    $stmt->execute([$gameAccount, md5($gamePassword), $pushId]);
    return [$gameAccount, $gamePassword];
}

function handleLoginQuery(PDO $db): never
{
    $userId = normalizeUser((string)($_GET['userId'] ?? ''));
    $sid = (string)($_GET['sid'] ?? '');
    $center = strtolower((string)($_GET['centerType'] ?? ''));
    if ($userId === null || $sid === '' || strlen($sid) > 256 || !validCenter($center)) {
        errorReply(1);
    }

    rateLimit($db, 'login_query');
    $stmt = $db->prepare('SELECT username FROM auth_sessions
        WHERE token_hash = ? AND username = ? AND center_type = ? AND expires_at >= ?');
    $stmt->execute([hash('sha256', $sid), $userId, $center, time()]);
    $sessionUser = $stmt->fetchColumn();
    if (!is_string($sessionUser) || !hash_equals($sessionUser, $userId)) {
        errorReply(2);
    }

    $stmt = $db->prepare('SELECT 1 FROM auth_accounts WHERE username = ? AND disabled = 0');
    $stmt->execute([$userId]);
    if (!$stmt->fetchColumn()) {
        errorReply(2);
    }

    [$gameAccount, $gamePassword] = syncGameAccount($userId, '');
    reply("error=0;{$gameAccount};{$gamePassword};\n");
}


function handleExtraQuery(PDO $db): never
{
    $userId = normalizeUser((string)($_GET['userId'] ?? ''));
    $sid = (string)($_GET['sid'] ?? '');
    $center = strtolower((string)($_GET['centerType'] ?? ''));
    if ($userId === null || $sid === '' || strlen($sid) > 256 || !validCenter($center)) {
        errorReply(1);
    }
    if (($_GET['__form__'] ?? '') !== 'app_client') {
        errorReply(1);
    }

    rateLimit($db, 'login_query_extra');
    $stmt = $db->prepare('SELECT username FROM auth_sessions
        WHERE token_hash = ? AND username = ? AND center_type = ? AND expires_at >= ?');
    $stmt->execute([hash('sha256', $sid), $userId, $center, time()]);
    $sessionUser = $stmt->fetchColumn();
    if (!is_string($sessionUser) || !hash_equals($sessionUser, $userId)) {
        errorReply(2);
    }

    // No optional client extra-info entries are configured on this server.
    // An empty 200 response means "no additions" without blocking login.
    reply('', 200);
}

try {
    $requestPath = parse_url((string)($_SERVER['REQUEST_URI'] ?? ''), PHP_URL_PATH);
    $authJsonRoute = in_array($requestPath, [
        '/auth.php',
        '/game_api/auth.php',
        '/loginproxy/auth.php',
        '/gateway/auth.php',
    ], true);
    $GLOBALS['auth_json_response'] = $authJsonRoute;
    $GLOBALS['auth_request_path'] = $requestPath;
    if ($authJsonRoute) {
        header('Content-Type: application/json; charset=utf-8');
    }
    if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'GET') {
        errorReply(1, 405);
    }
    if ($authJsonRoute) {
        // The bundled iOS login UI uses the older action/user/pass query form.
        // Normalize it into the account API's type/user/pwd form before dispatch.
        if (!isset($_GET['type']) && isset($_GET['action'])) {
            $action = strtolower((string)$_GET['action']);
            $_GET['type'] = match ($action) {
                'register', 'reg' => 'regist',
                default => $action,
            };
        }
        if (!isset($_GET['pwd']) && isset($_GET['pass'])) {
            $_GET['pwd'] = (string)$_GET['pass'];
        }
        if (!isset($_GET['centerType'])) {
            $_GET['centerType'] = 'dev';
        }
    }
    if ($requestPath === '/login_query_extra.php' || $requestPath === '/game_api/login_query_extra.php') {
        handleExtraQuery(openAuthDb());
    }
    if ($requestPath === '/login_query.php' || $requestPath === '/game_api/login_query.php') {
        handleLoginQuery(openAuthDb());
    }

    $type = (string)($_GET['type'] ?? '');
    $center = strtolower((string)($_GET['centerType'] ?? ''));
    if ($type === '' || !validCenter($center)) {
        errorReply(1, 400);
    }
    $db = openAuthDb();

    if ($type === 'request_regist') {
        rateLimit($db, $type);
        reply('error=0;user=u' . bin2hex(random_bytes(6)) . ";\n");
    }

    if ($type === 'rand_request') {
        rateLimit($db, $type);
        for ($attempt = 0; $attempt < 3; $attempt++) {
            $username = 'g' . bin2hex(random_bytes(6));
            $password = bin2hex(random_bytes(8));
            if (createAccount($db, $username, $password)) {
                $session = issueSession($db, $username, $center);
                reply("error=0;{$username};{$password};sessionkey={$session};\n");
            }
        }
        errorReply(3, 503);
    }

    if ($type === 'regist') {
        rateLimit($db, $type);
        $username = normalizeUser((string)($_GET['user'] ?? ''));
        $password = (string)($_GET['pwd'] ?? '');
        if ($username === null || strlen($password) < 6 || strlen($password) > 72) {
            errorReply(1, 400);
        }
        if (!createAccount($db, $username, $password)) {
            errorReply(3);
        }
        if (!empty($GLOBALS['auth_json_response'])) {
            $sid = issueSession($db, $username, $center);
            jsonReply(['status' => 0, 'msg' => '', 'userId' => $username, 'sid' => $sid]);
        }
        reply("error=0;\n");
    }

    if ($type === 'modify_pwd') {
        rateLimit($db, $type);
        $username = normalizeUser((string)($_GET['user'] ?? ''));
        $oldPassword = (string)($_GET['pwd'] ?? '');
        $newPassword = (string)($_GET['newpwd'] ?? '');
        if ($username === null || strlen($oldPassword) > 72 || strlen($newPassword) < 6 || strlen($newPassword) > 72) {
            errorReply(1, 400);
        }
        $stmt = $db->prepare('SELECT password_hash FROM auth_accounts WHERE username = ? AND disabled = 0');
        $stmt->execute([$username]);
        $hash = $stmt->fetchColumn();
        if (!is_string($hash) || !password_verify($oldPassword, $hash)) {
            errorReply(2);
        }
        $db->prepare('UPDATE auth_accounts SET password_hash = ? WHERE username = ?')
            ->execute([password_hash($newPassword, PASSWORD_DEFAULT), $username]);
        reply("error=0;\n");
    }

    if ($type === 'login') {
        rateLimit($db, $type);
        $username = normalizeUser((string)($_GET['user'] ?? ''));
        $password = (string)($_GET['pwd'] ?? '');
        if ($username === null || strlen($password) > 72) {
            errorReply(1, 400);
        }
        $stmt = $db->prepare('SELECT password_hash FROM auth_accounts WHERE username = ? AND disabled = 0');
        $stmt->execute([$username]);
        $hash = $stmt->fetchColumn();
        if (!is_string($hash) || !password_verify($password, $hash)) {
            errorReply(2);
        }
        if (!empty($GLOBALS['auth_json_response'])) {
            $sid = issueSession($db, $username, $center);
            jsonReply(['status' => 0, 'msg' => '', 'userId' => $username, 'sid' => $sid]);
        }
        $pushId = substr((string)($_GET['pushId'] ?? ''), 0, 128);
        [$gameAccount, $gamePassword] = syncGameAccount($username, $pushId);
        reply("error=0;{$gameAccount};{$gamePassword};\n");
    }

    if ($type === 'session_check') {
        $username = normalizeUser((string)($_GET['user'] ?? ''));
        $token = (string)($_GET['sessionkey'] ?? '');
        if ($username === null || strlen($token) > 256) {
            errorReply(1, 400);
        }
        $stmt = $db->prepare('SELECT username FROM auth_sessions WHERE token_hash = ? AND expires_at >= ?');
        $stmt->execute([hash('sha256', $token), time()]);
        $sessionUser = $stmt->fetchColumn();
        if (!is_string($sessionUser) || !hash_equals($sessionUser, $username)) {
            errorReply(2);
        }
        $stmt = $db->prepare('SELECT 1 FROM auth_accounts WHERE username = ? AND disabled = 0');
        $stmt->execute([$username]);
        if (!$stmt->fetchColumn()) {
            errorReply(2);
        }
        $pushId = substr((string)($_GET['pushId'] ?? ''), 0, 128);
        [$gameAccount, $gamePassword] = syncGameAccount($username, $pushId);
        $db->prepare('DELETE FROM auth_sessions WHERE token_hash = ?')->execute([hash('sha256', $token)]);
        reply("error=0;{$gameAccount};{$gamePassword};\n");
    }

    errorReply(1, 404);
} catch (Throwable $e) {
    error_log('TTYX account endpoint failed: ' . get_class($e));
    if (!empty($GLOBALS['auth_json_response'])) {
        jsonReply(['status' => 500, 'msg' => 'Service unavailable'], 503);
    }
    reply("error=2;return_msg=service unavailable;\n", 503);
}
