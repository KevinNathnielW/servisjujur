// Dijalankan saat build di Vercel (lihat "vercel-build" di package.json):
// 1) prisma migrate deploy  — pakai koneksi langsung (unpooled) Neon
// 2) seed data demo         — HANYA jika database masih kosong (tabel admins tanpa baris)
// Kredensial tidak pernah dicetak.
const { execFileSync } = require('child_process');
const path = require('path');

const ROOT = path.join(__dirname, '..');
const direct = process.env.DATABASE_URL_UNPOOLED || process.env.DATABASE_URL;

if (!direct) {
  console.error('[build] DATABASE_URL tidak ditemukan. Sambungkan database Neon ke project (prefix DATABASE).');
  process.exit(1);
}

const env = { ...process.env, DATABASE_URL: direct };
const prisma = (args) =>
  execFileSync(process.execPath, [path.join(ROOT, 'node_modules', 'prisma', 'build', 'index.js'), ...args], {
    cwd: ROOT, env, stdio: 'inherit',
  });

console.log('[build] Menjalankan migrasi Prisma…');
prisma(['migrate', 'deploy']);

(async () => {
  const { Client } = require('pg');
  const c = new Client({ connectionString: direct, ssl: { rejectUnauthorized: false } });
  await c.connect();
  const { rows } = await c.query('SELECT COUNT(*)::int AS n FROM admins');
  await c.end();
  if (rows[0].n > 0) {
    console.log('[build] Data sudah ada — seed dilewati.');
    return;
  }
  console.log('[build] Database kosong — mengisi data demo…');
  prisma(['db', 'execute', '--file', 'db/seed_demo.sql', '--schema', 'prisma/schema.prisma']);
  console.log('[build] Seed selesai.');
})().catch((e) => {
  console.error('[build] Gagal:', e.message);
  process.exit(1);
});
