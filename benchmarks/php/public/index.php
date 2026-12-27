<?php
declare(strict_types=1);

// =========================================================================
// PHP 8.5 Benchmark App (5 Focused Routes)
// Mirrors benchmarks/rhp/app.rhp for apples-to-apples comparison
// =========================================================================

function getPdo(): PDO
{
    static $pdo = null;
    if ($pdo instanceof PDO) {
        return $pdo;
    }

    $host = getenv('BENCH_DB_HOST') ?: '127.0.0.1';
    $port = getenv('BENCH_DB_PORT') ?: '5432';
    $name = getenv('BENCH_DB_NAME') ?: 'rhp_benchmark';
    $user = getenv('BENCH_DB_USER') ?: 'rhp_bench';
    $pass = getenv('BENCH_DB_PASS') ?: 'rhp_bench';

    $dsn = "pgsql:host={$host};port={$port};dbname={$name}";
    $pdo = new PDO($dsn, $user, $pass, [
        PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
        PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
        PDO::ATTR_PERSISTENT => true,
    ]);

    return $pdo;
}

function sendJson(array $payload, int $status = 200): void
{
    http_response_code($status);
    header('Content-Type: application/json; charset=utf-8');
    echo json_encode($payload, JSON_UNESCAPED_SLASHES);
}

function clampQueries(int $raw): int
{
    if ($raw < 1) {
        return 1;
    }
    if ($raw > 100) {
        return 100;
    }
    return $raw;
}

function queryWorldRows(int $queries): array
{
    $pdo = getPdo();
    $stmt = $pdo->prepare('SELECT id, randomnumber FROM world WHERE id = ?');
    $rows = [];
    for ($i = 0; $i < $queries; $i++) {
        $id = (($i * 73) % 10000) + 1;
        $stmt->execute([$id]);
        $row = $stmt->fetch();
        $rows[] = $row !== false ? $row : ['id' => $id, 'randomnumber' => 0];
    }
    return $rows;
}

function cacheGet(string $key, mixed $default = null): mixed
{
    if (function_exists('apcu_fetch')) {
        $ok = false;
        $val = apcu_fetch($key, $ok);
        return $ok ? $val : $default;
    }

    $path = sys_get_temp_dir() . '/rhp_bench_cache_' . md5($key) . '.json';
    if (is_file($path)) {
        $raw = file_get_contents($path);
        if ($raw !== false) {
            $decoded = json_decode($raw, true);
            if ($decoded !== null) {
                return $decoded;
            }
        }
    }
    return $default;
}

function cacheSet(string $key, mixed $value): void
{
    if (function_exists('apcu_store')) {
        apcu_store($key, $value);
        return;
    }

    $path = sys_get_temp_dir() . '/rhp_bench_cache_' . md5($key) . '.json';
    file_put_contents($path, json_encode($value), LOCK_EX);
}

function handleJson(): void
{
    sendJson([
        'status' => 'ok',
        'message' => 'Hello, World!',
    ]);
}

function handleCompute(): void
{
    $n = 1000;
    $filtered = [];
    for ($i = 1; $i <= $n; $i++) {
        $score = (($i * 37) % 997) + 1;
        if ($score % 2 === 0) {
            $filtered[] = $score * 3;
        }
    }

    sort($filtered, SORT_NUMERIC);
    $count = count($filtered);
    $checksum = array_sum($filtered);
    $top5 = $count > 5 ? array_slice($filtered, $count - 5) : $filtered;

    sendJson([
        'status' => 'ok',
        'processed' => $n,
        'matched' => $count,
        'checksum' => $checksum,
        'top' => $top5,
    ]);
}

function handleDb(int $queries): void
{
    $n = clampQueries($queries);
    $rows = queryWorldRows($n);
    sendJson([
        'status' => 'ok',
        'queries' => $n,
        'rows' => $rows,
    ]);
}

function handleIo(): void
{
    $prev = (int) cacheGet('io:counter', 0);
    $next = $prev + 1;
    cacheSet('io:counter', $next);

    if (session_status() !== PHP_SESSION_ACTIVE) {
        session_start();
    }
    $_SESSION['bench_last_io'] = (string) $next;
    $sessionVal = (string) ($_SESSION['bench_last_io'] ?? '0');

    $samplePath = __DIR__ . '/../data/sample.txt';
    $fileContent = is_file($samplePath) ? (string) file_get_contents($samplePath) : '';

    sendJson([
        'status' => 'ok',
        'cache_hits' => $next,
        'session_val' => $sessionVal,
        'file_bytes' => strlen($fileContent),
    ]);
}

function handleApp(): void
{
    if (session_status() !== PHP_SESSION_ACTIVE) {
        session_start();
    }
    if (!isset($_SESSION['bench_user'])) {
        $_SESSION['bench_user'] = 'bench_guest';
    }
    $user = (string) $_SESSION['bench_user'];

    $cfg = cacheGet('app:config', null);
    if (!is_array($cfg)) {
        $cfg = ['version' => '1.0', 'region' => 'local'];
        cacheSet('app:config', $cfg);
    }

    $rows = queryWorldRows(2);

    sendJson([
        'status' => 'ok',
        'user' => $user,
        'config' => $cfg,
        'queries' => 2,
        'rows' => $rows,
    ]);
}

function handleIsolation(): void
{
    $tenantId = (string) ($_SERVER['HTTP_X_TENANT_ID'] ?? 'anon');
    $nonce = (string) ($_SERVER['HTTP_X_REQUEST_NONCE'] ?? '');
    $fail = (string) ($_GET['fail'] ?? '0');

    $ctx = [
        'tenant_id' => $tenantId,
        'nonce' => $nonce,
        'tag' => $tenantId . ':' . $nonce,
    ];
    $GLOBALS['bench_isolation_probe'] = $ctx['tag'];

    try {
        if ($fail === '1') {
            throw new RuntimeException('Simulated isolation failure');
        }
        sendJson([
            'status' => 'ok',
            'tenant_id' => $ctx['tenant_id'],
            'nonce' => $ctx['nonce'],
            'keys' => array_keys($ctx),
        ]);
    } catch (Throwable $e) {
        sendJson([
            'status' => 'error',
            'message' => $e->getMessage(),
        ], 500);
    }
}

// =========================================================================
// HTTP Request Dispatch
// =========================================================================

$rawUri = $_SERVER['REQUEST_URI'] ?? '/';
$path = parse_url($rawUri, PHP_URL_PATH) ?: '/';

match ($path) {
    '/json' => handleJson(),
    '/compute' => handleCompute(),
    '/db' => handleDb((int) ($_GET['queries'] ?? 1)),
    '/io' => handleIo(),
    '/app' => handleApp(),
    '/isolation' => handleIsolation(),
    default => sendJson([
        'status' => 'error',
        'message' => 'Not Found',
        'path' => $path,
    ], 404),
};
