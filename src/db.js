// Lapisan database.
// - DATABASE_URL diisi (lihat .env): PostgreSQL sungguhan — lokal (pgAdmin) atau Supabase.
//   Struktur tabel dibuat lewat Prisma: `npm run db:migrate`, data demo: `npm run db:seed`.
// - Tanpa DATABASE_URL: PGlite (PostgreSQL dalam WASM) di folder .pglite, otomatis
//   menjalankan migrasi Prisma + seed_demo.sql saat pertama jalan.
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..');
let impl = null;

// SSL hanya untuk server remote (Supabase). PostgreSQL lokal tidak memakai SSL.
function sslOption(url) {
  if (process.env.PGSSL === 'disable') return false;
  if (process.env.PGSSL === 'require') return { rejectUnauthorized: false };
  try {
    const u = new URL(url);
    if (u.searchParams.get('sslmode') === 'disable') return false;
    if (['localhost', '127.0.0.1', '::1', '[::1]'].includes(u.hostname)) return false;
  } catch { /* biarkan default */ }
  return { rejectUnauthorized: false };
}

// Prisma memakai ?schema=public, pg tidak mengenalnya — buang parameter khusus Prisma.
function pgConnectionString(url) {
  try {
    const u = new URL(url);
    ['schema', 'connection_limit', 'pool_timeout', 'pgbouncer'].forEach((k) => u.searchParams.delete(k));
    return u.toString();
  } catch {
    return url;
  }
}

function migrationFiles() {
  const dir = path.join(ROOT, 'prisma', 'migrations');
  return fs.readdirSync(dir, { withFileTypes: true })
    .filter((d) => d.isDirectory())
    .map((d) => path.join(dir, d.name, 'migration.sql'))
    .filter((f) => fs.existsSync(f))
    .sort();
}

async function initPg() {
  const { Pool, types } = require('pg');
  types.setTypeParser(1700, (v) => (v === null ? null : Number(v))); // NUMERIC → number
  types.setTypeParser(20, (v) => (v === null ? null : Number(v)));   // BIGINT (COUNT) → number
  const pool = new Pool({
    connectionString: pgConnectionString(process.env.DATABASE_URL),
    max: Number(process.env.PG_POOL_MAX || 5),
    ssl: sslOption(process.env.DATABASE_URL),
  });
  // Cek koneksi + pastikan migrasi sudah dijalankan, supaya pesan errornya jelas.
  const c = await pool.query("SELECT to_regclass('public.services') AS t");
  if (!c.rows[0].t) {
    throw new Error('Tabel belum ada. Jalankan dulu: npm run db:migrate lalu npm run db:seed');
  }
  return {
    kind: 'postgres',
    query: (text, params = []) => pool.query(text, params),
    async tx(fn) {
      const client = await pool.connect();
      try {
        await client.query('BEGIN');
        const result = await fn((t, p = []) => client.query(t, p));
        await client.query('COMMIT');
        return result;
      } catch (e) {
        await client.query('ROLLBACK').catch(() => {});
        throw e;
      } finally {
        client.release();
      }
    },
  };
}

async function initPglite() {
  const { PGlite, types } = await import('@electric-sql/pglite');
  const dataDir = process.env.PGLITE_DIR || path.join(ROOT, '.pglite');
  const fresh = !fs.existsSync(dataDir);
  const parsers = {
    [types.NUMERIC]: (v) => (v === null ? null : Number(v)),
    [types.INT8]: (v) => (v === null ? null : Number(v)),
  };
  const db = new PGlite(dataDir, { parsers });
  await db.waitReady;

  const exists = await db.query("SELECT to_regclass('public.services') AS t");
  if (fresh || !exists.rows[0].t) {
    console.log('[db] Menyiapkan database PGlite (migrasi Prisma + seed_demo.sql)…');
    for (const f of migrationFiles()) await db.exec(fs.readFileSync(f, 'utf8'));
    await db.exec(fs.readFileSync(path.join(ROOT, 'db', 'seed_demo.sql'), 'utf8'));
  }

  // PGlite hanya satu koneksi: antrekan transaksi agar tidak saling tumpang tindih.
  let chain = Promise.resolve();
  const serial = (fn) => {
    const run = chain.then(fn, fn);
    chain = run.catch(() => {});
    return run;
  };

  const norm = (r) => ({ ...r, rowCount: r.affectedRows ?? r.rows.length });
  return {
    kind: 'pglite',
    query: (text, params = []) => serial(() => db.query(text, params).then(norm)),
    tx: (fn) => serial(() => db.transaction((t) => fn((q, p = []) => t.query(q, p).then(norm)))),
  };
}

async function get() {
  if (!impl) {
    if (!process.env.DATABASE_URL && process.env.VERCEL) {
      throw new Error('DATABASE_URL belum diatur di Environment Variables Vercel.');
    }
    impl = (process.env.DATABASE_URL ? initPg() : initPglite()).catch((e) => {
      impl = null;
      throw e;
    });
  }
  return impl;
}

module.exports = {
  async query(text, params) {
    return (await get()).query(text, params);
  },
  async one(text, params) {
    const r = await (await get()).query(text, params);
    return r.rows[0] || null;
  },
  async many(text, params) {
    const r = await (await get()).query(text, params);
    return r.rows;
  },
  async tx(fn) {
    return (await get()).tx(fn);
  },
  ready: get,
};
