<?php

use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Route;

Route::get('/io', function (Request $request) {
    $prev = (int) Cache::get('io:counter', 0);
    $next = $prev + 1;
    Cache::put('io:counter', $next, 3600);

    $request->session()->put('bench_last_io', (string) $next);
    $sessionVal = (string) $request->session()->get('bench_last_io', '0');

    $samplePath = base_path('data/sample.txt');
    $fileContent = is_file($samplePath) ? (string) file_get_contents($samplePath) : '';

    return response()->json([
        'status' => 'ok',
        'cache_hits' => $next,
        'session_val' => $sessionVal,
        'file_bytes' => strlen($fileContent),
    ], 200, [], JSON_UNESCAPED_SLASHES);
});

Route::get('/app', function (Request $request) {
    if (!$request->session()->has('bench_user')) {
        $request->session()->put('bench_user', 'bench_guest');
    }
    $user = (string) $request->session()->get('bench_user');

    $cfg = Cache::get('app:config');
    if (!is_array($cfg)) {
        $cfg = ['version' => '1.0', 'region' => 'local'];
        Cache::put('app:config', $cfg, 3600);
    }

    $rows = [];
    for ($i = 0; $i < 2; $i++) {
        $id = (($i * 73) % 10000) + 1;
        $row = DB::selectOne('SELECT id, randomnumber FROM world WHERE id = ?', [$id]);
        $rows[] = $row !== null
            ? ['id' => (int) $row->id, 'randomnumber' => (int) $row->randomnumber]
            : ['id' => $id, 'randomnumber' => 0];
    }

    return response()->json([
        'status' => 'ok',
        'user' => $user,
        'config' => $cfg,
        'queries' => 2,
        'rows' => $rows,
    ], 200, [], JSON_UNESCAPED_SLASHES);
});
