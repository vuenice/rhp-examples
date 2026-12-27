// =========================================================================
// Bun Benchmark App (5 Focused Routes)
// Mirrors benchmarks/rhp/app.rhp and benchmarks/php/public/index.php
// =========================================================================

import path from 'node:path';
import postgres from 'postgres';

const SAMPLE_PATH = path.join(import.meta.dir, 'data', 'sample.txt');

const HOST = process.env.BENCH_BUN_HOST || '127.0.0.1';
const PORT = Number.parseInt(process.env.BENCH_BUN_PORT || '8083', 10);
const WORKERS = Math.max(1, Number.parseInt(process.env.BENCH_WORKERS || '8', 10) || 8);
const IS_WORKER = process.env.BENCH_BUN_WORKER === '1';
const DEFAULT_POOL_MAX = Math.min(32, Math.max(4, Math.floor(64 / WORKERS)));
const POOL_MAX = Math.max(1, Number.parseInt(process.env.BENCH_DB_POOL_MAX || String(DEFAULT_POOL_MAX), 10) || DEFAULT_POOL_MAX);

type SqlClient = ReturnType<typeof postgres>;
let sql: SqlClient | null = null;

function getSql(): SqlClient {
  if (sql) {
    return sql;
  }
  const connectionString = process.env.DATABASE_URL;
  sql = connectionString
    ? postgres(connectionString, { max: POOL_MAX })
    : postgres({
        host: process.env.BENCH_DB_HOST || '127.0.0.1',
        port: Number.parseInt(process.env.BENCH_DB_PORT || '5432', 10),
        database: process.env.BENCH_DB_NAME || 'rhp_benchmark',
        username: process.env.BENCH_DB_USER || 'rhp_bench',
        password: process.env.BENCH_DB_PASS || 'rhp_bench',
        max: POOL_MAX,
      });
  return sql;
}

const MAX_SESSIONS = Math.max(100, Number.parseInt(process.env.BENCH_MAX_SESSIONS || '10000', 10) || 10000);
const SESSION_TTL_MS = Math.max(1000, Number.parseInt(process.env.BENCH_SESSION_TTL_MS || '300000', 10) || 300000);

interface SessionEntry {
  data: Map<string, string>;
  expiresAt: number;
}

// Persistent in-memory cache and bounded LRU+TTL session store
const benchCache = new Map<string, unknown>([
  ['app:config', { version: '1.0', region: 'local' }],
  ['io:counter', 0],
]);
const sessions = new Map<string, SessionEntry>();

function getOrCreateSession(req: Request): {
  sid: string;
  data: Map<string, string>;
  isNew: boolean;
} {
  const now = Date.now();
  const cookieHeader = req.headers.get('cookie') || '';
  const match = cookieHeader.match(/(?:^|;\s*)BENCH_SID=([^;]+)/);
  if (match) {
    const existing = sessions.get(match[1]);
    if (existing) {
      if (existing.expiresAt > now) {
        // Refresh LRU position and TTL
        sessions.delete(match[1]);
        existing.expiresAt = now + SESSION_TTL_MS;
        sessions.set(match[1], existing);
        return { sid: match[1], data: existing.data, isNew: false };
      }
      sessions.delete(match[1]);
    }
  }
  while (sessions.size >= MAX_SESSIONS) {
    const oldestKey = sessions.keys().next().value;
    if (oldestKey === undefined) break;
    sessions.delete(oldestKey);
  }
  const sid = crypto.randomUUID();
  const data = new Map<string, string>();
  sessions.set(sid, { data, expiresAt: now + SESSION_TTL_MS });
  return { sid, data, isNew: true };
}

function jsonResponse(
  payload: unknown,
  status = 200,
  setCookieSid: string | null = null,
): Response {
  const headers: Record<string, string> = {
    'Content-Type': 'application/json; charset=utf-8',
  };
  if (setCookieSid) {
    headers['Set-Cookie'] = `BENCH_SID=${setCookieSid}; Path=/; HttpOnly`;
  }
  return new Response(JSON.stringify(payload), { status, headers });
}

function clampQueries(raw: string | null): number {
  const n = Number.parseInt(raw || '1', 10);
  if (Number.isNaN(n) || n < 1) return 1;
  if (n > 100) return 100;
  return n;
}

async function queryWorldRows(queries: number) {
  const db = getSql();
  const rows = new Array(queries);
  for (let i = 0; i < queries; i++) {
    const id = ((i * 73) % 10000) + 1;
    const res = await db`SELECT id, randomnumber FROM world WHERE id = ${id}`;
    rows[i] = res.length > 0 ? res[0] : { id, randomnumber: 0 };
  }
  return rows;
}

function handleJson(): Response {
  return jsonResponse({
    status: 'ok',
    message: 'Hello, World!',
  });
}

function handleCompute(): Response {
  const n = 1000;
  const filtered: number[] = [];
  for (let i = 1; i <= n; i++) {
    const score = ((i * 37) % 997) + 1;
    if (score % 2 === 0) {
      filtered.push(score * 3);
    }
  }

  filtered.sort((a, b) => a - b);
  const count = filtered.length;
  let checksum = 0;
  for (let i = 0; i < count; i++) {
    checksum += filtered[i];
  }
  const top5 = count > 5 ? filtered.slice(count - 5) : filtered;

  return jsonResponse({
    status: 'ok',
    processed: n,
    matched: count,
    checksum,
    top: top5,
  });
}

async function handleDb(queriesParam: string | null): Promise<Response> {
  const n = clampQueries(queriesParam);
  const rows = await queryWorldRows(n);
  return jsonResponse({
    status: 'ok',
    queries: n,
    rows,
  });
}

async function handleIo(req: Request): Promise<Response> {
  const prev = Number(benchCache.get('io:counter') || 0);
  const next = prev + 1;
  benchCache.set('io:counter', next);

  const session = getOrCreateSession(req);
  session.data.set('bench_last_io', String(next));
  const sessionVal = session.data.get('bench_last_io') || '0';

  let fileBytes = 0;
  const file = Bun.file(SAMPLE_PATH);
  if (await file.exists()) {
    const buf = await file.arrayBuffer();
    fileBytes = buf.byteLength;
  }

  return jsonResponse(
    {
      status: 'ok',
      cache_hits: next,
      session_val: sessionVal,
      file_bytes: fileBytes,
    },
    200,
    session.isNew ? session.sid : null,
  );
}

async function handleApp(req: Request): Promise<Response> {
  const session = getOrCreateSession(req);
  if (!session.data.has('bench_user')) {
    session.data.set('bench_user', 'bench_guest');
  }
  const user = session.data.get('bench_user') || 'bench_guest';

  let cfg = benchCache.get('app:config');
  if (!cfg) {
    cfg = { version: '1.0', region: 'local' };
    benchCache.set('app:config', cfg);
  }

  const rows = await queryWorldRows(2);

  return jsonResponse(
    {
      status: 'ok',
      user,
      config: cfg,
      queries: 2,
      rows,
    },
    200,
    session.isNew ? session.sid : null,
  );
}

import { AsyncLocalStorage } from 'node:async_hooks';

const isolationAls = new AsyncLocalStorage<Map<string, string>>();

async function handleIsolation(req: Request, failParam: string | null): Promise<Response> {
  const tenantId = req.headers.get('x-tenant-id') || 'anon';
  const nonce = req.headers.get('x-request-nonce') || '';
  const ctx = new Map<string, string>([
    ['tenant_id', tenantId],
    ['nonce', nonce],
    ['tag', `${tenantId}:${nonce}`],
  ]);

  return await isolationAls.run(ctx, async () => {
    await Promise.resolve();
    if (failParam === '1') {
      throw new Error('Simulated isolation failure');
    }
    const scoped = isolationAls.getStore()!;
    return jsonResponse({
      status: 'ok',
      tenant_id: scoped.get('tenant_id'),
      nonce: scoped.get('nonce'),
      keys: Array.from(scoped.keys()),
    });
  });
}

function startWorkerServer() {
  Bun.serve({
    hostname: HOST,
    port: PORT,
    reusePort: WORKERS > 1,
    async fetch(req) {
      try {
        const url = new URL(req.url);
        const pathname = url.pathname;

        if (pathname === '/json') {
          return handleJson();
        }
        if (pathname === '/compute') {
          return handleCompute();
        }
        if (pathname === '/db') {
          return await handleDb(url.searchParams.get('queries'));
        }
        if (pathname === '/io') {
          return await handleIo(req);
        }
        if (pathname === '/app') {
          return await handleApp(req);
        }
        if (pathname === '/isolation') {
          return await handleIsolation(req, url.searchParams.get('fail'));
        }

        return jsonResponse(
          {
            status: 'error',
            message: 'Not Found',
            path: pathname,
          },
          404,
        );
      } catch (err) {
        return jsonResponse(
          {
            status: 'error',
            message: err instanceof Error ? err.message : 'Internal Server Error',
          },
          500,
        );
      }
    },
  });
}

if (WORKERS > 1 && !IS_WORKER) {
  const children: ReturnType<typeof Bun.spawn>[] = [];
  for (let i = 0; i < WORKERS; i++) {
    children.push(
      Bun.spawn([process.execPath, 'run', import.meta.path], {
        env: { ...process.env, BENCH_BUN_WORKER: '1', BENCH_WORKERS: String(WORKERS) },
        stdout: 'inherit',
        stderr: 'inherit',
      }),
    );
  }
  console.log(`Bun benchmark server listening on http://${HOST}:${PORT} (workers=${WORKERS}, reusePort=true, pool_max=${POOL_MAX}/worker)`);
  const shutdown = () => {
    for (const child of children) {
      child.kill('SIGTERM');
    }
    process.exit(0);
  };
  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);
  await Promise.all(children.map((c) => c.exited));
} else {
  startWorkerServer();
  if (WORKERS === 1) {
    console.log(`Bun benchmark server listening on http://${HOST}:${PORT} (workers=1, pool_max=${POOL_MAX})`);
  }
}
