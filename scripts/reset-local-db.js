// Hapus database lokal (PGlite) supaya schema.sql + seed_demo.sql dijalankan ulang saat server start.
const fs = require('fs');
const path = require('path');
const dir = path.join(__dirname, '..', '.pglite');
fs.rmSync(dir, { recursive: true, force: true });
fs.rmSync(path.join(__dirname, '..', 'uploads'), { recursive: true, force: true });
console.log('Database lokal direset. Jalankan "npm start" untuk mengisi ulang data demo.');
