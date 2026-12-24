// =========================================================================
// Node.js Benchmark App (5 Focused Routes)
// Mirrors benchmarks/rhp/app.rhp and benchmarks/php/public/index.php
// =========================================================================

import http from 'node:http';
import fs from 'node:fs/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';
import pg from 'pg';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const SAMPLE_PATH = path.join(__dirname, 'data', 'sample.txt');

const HOST = process.env.BENCH_NODE_HOST || '127.0.0.1';
const PORT = Number.parseInt(process.env.BENCH_NODE_PORT || '8082', 10);

const { Pool } = pg;
let pool = null;

function getPool() {
  if (pool) {
    return pool;
  }
  const connectionString = process.env.DATABASE_URL;
  pool = connectionString
    ? new Pool({ connectionString, max: 32 })
    : new Pool({
        host: process.env.BENCH_DB_HOST || '127.0.0.1',
        port: Number.parseInt(process.env.BENCH_DB_PORT || '5432', 10),
        database: process.env.BENCH_DB_NAME || 'rhp_benchmark',
        user: process.env.BENCH_DB_USER || 'rhp_bench',
        password: process.env.BENCH_DB_PASS || 'rhp_bench',
        max: 32,
      });
  return pool;
}

// Persistent in-memory cache and session store
const benchCache = new Map([
  ['app:config', { version: '1.0', region: 'local' }],
  ['io:counter', 0],
]);
const sessions = new Map();

function getOrCreateSession(req) {
  const cookieHeader = req.headers.cookie || '';
  const match = cookieHeader.match(/(?:^|;\s*)BENCH_SID=([^;]+)/);
  if (match && sessions.has(match[1])) {
    return { sid: match[1], data: sessions.get(match[1]), isNew: false };
  }
  const sid = crypto.randomBytes(16).toString('hex');
  const data = new Map();
  sessions.set(sid, data);
  return { sid, data, isNew: true };
}

function sendJson(res, payload, status = 200, setCookieSid = null) {
  const body = JSON.stringify(payload);
  const headers = {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(body),
  };
  if (setCookieSid) {
    headers['Set-Cookie'] = `BENCH_SID=${setCookieSid}; Path=/; HttpOnly`;
  }
  res.writeHead(status, headers);
  res.end(body);
}

function clampQueries(raw) {
  const n = Number.parseInt(raw || '1', 10);
  if (Number.isNaN(n) || n < 1) return 1;
  if (n > 100) return 100;
  return n;
}

async function queryWorldRows(queries) {
  const db = getPool();
  const rows = new Array(queries);
  for (let i = 0; i < queries; i++) {
    const id = ((i * 73) % 10000) + 1;
    const result = await db.query('SELECT id, randomnumber FROM world WHERE id = $1', [id]);
    rows[i] = result.rows.length > 0 ? result.rows[0] : { id, randomnumber: 0 };
  }
  return rows;
}

function handleJson(res) {
  sendJson(res, {
    status: 'ok',
    message: 'Hello, World!',
  });
}

function handleCompute(res) {
  const n = 1000;
  const filtered = [];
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

  sendJson(res, {
    status: 'ok',
    processed: n,
    matched: count,
    checksum,
    top: top5,
  });
}

async function handleDb(res, queriesParam) {
  const n = clampQueries(queriesParam);
  const rows = await queryWorldRows(n);
  sendJson(res, {
    status: 'ok',
    queries: n,
    rows,
  });
}

async function handleIo(req, res) {
  const prev = Number(benchCache.get('io:counter') || 0);
  const next = prev + 1;
  benchCache.set('io:counter', next);

  const session = getOrCreateSession(req);
  session.data.set('bench_last_io', String(next));
  const sessionVal = session.data.get('bench_last_io') || '0';

  let fileBytes = 0;
  try {
    const content = await fs.readFile(SAMPLE_PATH);
    fileBytes = content.byteLength;
  } catch {
    fileBytes = 0;
  }

  sendJson(
    res,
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

async function handleApp(req, res) {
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

  sendJson(
    res,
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

const server = http.createServer(async (req, res) => {
  try {
    const url = new URL(req.url || '/', `http://${req.headers.host || '127.0.0.1'}`);
    const pathname = url.pathname;

    if (pathname === '/json') {
      handleJson(res);
      return;
    }
    if (pathname === '/compute') {
      handleCompute(res);
      return;
    }
    if (pathname === '/db') {
      await handleDb(res, url.searchParams.get('queries'));
      return;
    }
    if (pathname === '/io') {
      await handleIo(req, res);
      return;
    }
    if (pathname === '/app') {
      await handleApp(req, res);
      return;
    }

    sendJson(
      res,
      {
        status: 'error',
        message: 'Not Found',
        path: pathname,
      },
      404,
    );
  } catch (err) {
    sendJson(
      res,
      {
        status: 'error',
        message: err instanceof Error ? err.message : 'Internal Server Error',
      },
      500,
    );
  }
});

server.listen(PORT, HOST, () => {
  console.log(`Node benchmark server listening on http://${HOST}:${PORT}`);
});
