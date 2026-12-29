<?php

use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Route;

Route::get('/json', function () {
    return response()->json([
        'status' => 'ok',
        'message' => 'Hello, World!',
    ], 200, [], JSON_UNESCAPED_SLASHES);
});

Route::get('/compute', function () {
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

    return response()->json([
        'status' => 'ok',
        'processed' => $n,
        'matched' => $count,
        'checksum' => $checksum,
        'top' => $top5,
    ], 200, [], JSON_UNESCAPED_SLASHES);
});

Route::get('/db', function (Request $request) {
    $raw = (int) $request->query('queries', 1);
    $n = max(1, min(100, $raw));

    $rows = [];
    for ($i = 0; $i < $n; $i++) {
        $id = (($i * 73) % 10000) + 1;
        $row = DB::selectOne('SELECT id, randomnumber FROM world WHERE id = ?', [$id]);
        $rows[] = $row !== null
            ? ['id' => (int) $row->id, 'randomnumber' => (int) $row->randomnumber]
            : ['id' => $id, 'randomnumber' => 0];
    }

    return response()->json([
        'status' => 'ok',
        'queries' => $n,
        'rows' => $rows,
    ], 200, [], JSON_UNESCAPED_SLASHES);
});

Route::get('/isolation', function (Request $request) {
    $tenantId = (string) $request->header('X-Tenant-Id', 'anon');
    $nonce = (string) $request->header('X-Request-Nonce', '');
    $fail = (string) $request->query('fail', '0');

    $ctx = [
        'tenant_id' => $tenantId,
        'nonce' => $nonce,
        'tag' => $tenantId . ':' . $nonce,
    ];

    try {
        if ($fail === '1') {
            throw new \RuntimeException('Simulated isolation failure');
        }

        return response()->json([
            'status' => 'ok',
            'tenant_id' => $ctx['tenant_id'],
            'nonce' => $ctx['nonce'],
            'keys' => array_keys($ctx),
        ], 200, [], JSON_UNESCAPED_SLASHES);
    } catch (\Throwable $e) {
        return response()->json([
            'status' => 'error',
            'message' => $e->getMessage(),
        ], 500, [], JSON_UNESCAPED_SLASHES);
    }
});
