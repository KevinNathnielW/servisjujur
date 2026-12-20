// Penyimpanan foto bukti diagnosa. Urutan pilihan:
// 1. Supabase Storage  — jika SUPABASE_URL + SUPABASE_SECRET_KEY diisi (bucket privat, signed URL).
// 2. Vercel Blob       — jika BLOB_STORE_ID (+ OIDC Vercel) atau BLOB_READ_WRITE_TOKEN ada
//                        (otomatis di Vercel setelah store "servisjujur-foto" disambungkan).
//                        Permanen; di database tersimpan sebagai "blob:<pathname>".
//                        Akses mengikuti tipe store (default public; BLOB_ACCESS=private untuk store privat).
// 3. Folder lokal      — uploads/ di laptop. Di Vercel tanpa Blob: /tmp (sementara, bisa hilang).
//
// Foto SELALU dilayani lewat route berotorisasi /foto/:id (lihat routes/photo.js):
// file Blob diambil oleh server lalu diteruskan, sehingga URL Blob tidak pernah sampai ke browser.
const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');

const ROOT = path.join(__dirname, '..');
const LOCAL_DIR = process.env.VERCEL ? path.join(os.tmpdir(), 'uploads') : path.join(ROOT, 'uploads');
const SEED_DIR = path.join(ROOT, 'public', 'seed');
const MISSING = path.join(ROOT, 'public', 'img', 'foto-tidak-tersedia.svg');
const BUCKET = process.env.SUPABASE_BUCKET || 'diagnosa';
const BLOB_PREFIX = 'blob:';
const BLOB_ACCESS = process.env.BLOB_ACCESS === 'private' ? 'private' : 'public';

let supabase = null;
function supabaseClient() {
  if (!process.env.SUPABASE_URL || !process.env.SUPABASE_SECRET_KEY) return null;
  if (!supabase) {
    const { createClient } = require('@supabase/supabase-js');
    supabase = createClient(process.env.SUPABASE_URL, process.env.SUPABASE_SECRET_KEY, {
      auth: { persistSession: false },
    });
  }
  return supabase;
}

const useBlob = () => !!(process.env.BLOB_STORE_ID || process.env.BLOB_READ_WRITE_TOKEN);

const ALLOWED = { 'image/jpeg': '.jpg', 'image/png': '.png' };

function looksLikeImage(buf, mime) {
  if (mime === 'image/png') return buf.slice(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]));
  if (mime === 'image/jpeg') return buf[0] === 0xff && buf[1] === 0xd8 && buf[2] === 0xff;
  return false;
}

async function savePhoto(file, serviceId) {
  const ext = ALLOWED[file.mimetype];
  if (!ext || !looksLikeImage(file.buffer, file.mimetype)) {
    throw new Error('Foto harus berformat JPG atau PNG.');
  }
  const name = `service-${serviceId}/${crypto.randomBytes(16).toString('hex')}${ext}`;

  const sb = supabaseClient();
  if (sb) {
    const { error } = await sb.storage.from(BUCKET).upload(name, file.buffer, {
      contentType: file.mimetype,
      upsert: false,
    });
    if (error) throw new Error('Gagal mengunggah foto: ' + error.message);
    return name;
  }

  if (useBlob()) {
    const { put } = require('@vercel/blob');
    try {
      // Store "servisjujur-foto" bertipe Public: nama file acak 32 heksa (tidak bisa ditebak) dan
      // URL Blob tidak pernah dikirim ke browser — foto selalu diteruskan server lewat /foto/:id.
      const blob = await put(`diagnosa/${name}`, file.buffer, {
        access: BLOB_ACCESS,
        contentType: file.mimetype,
        addRandomSuffix: false,
      });
      return BLOB_PREFIX + blob.pathname; // disimpan di diagnostics.photo_proof_path
    } catch (e) {
      throw new Error('Gagal mengunggah foto ke penyimpanan: ' + e.message);
    }
  }

  const dest = path.join(LOCAL_DIR, name);
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  fs.writeFileSync(dest, file.buffer);
  return name;
}

// Foto yang tercatat di database tetapi filenya sudah tidak ada (mis. dulu tersimpan di /tmp Vercel).
function sendMissing(res) {
  res.set('Cache-Control', 'no-store');
  res.set('X-Photo-Missing', '1');
  return res.type('image/svg+xml').sendFile(MISSING);
}

async function sendPhoto(res, photoPath) {
  if (photoPath.startsWith('seed/')) {
    return res.sendFile(path.join(SEED_DIR, path.basename(photoPath)));
  }

  if (photoPath.startsWith(BLOB_PREFIX)) {
    try {
      const { get } = require('@vercel/blob');
      const r = await get(photoPath.slice(BLOB_PREFIX.length), { access: BLOB_ACCESS });
      if (!r || r.statusCode !== 200 || !r.stream) return sendMissing(res);
      const type = r.blob.contentType || 'image/jpeg';
      if (!/^image\/(png|jpeg)$/.test(type)) return sendMissing(res);
      res.set('Content-Type', type);
      res.set('Cache-Control', 'private, max-age=300');
      const { Readable } = require('stream');
      return Readable.fromWeb(r.stream).pipe(res);
    } catch (e) {
      console.error('[foto] gagal membaca blob:', e.message);
      return sendMissing(res);
    }
  }

  const sb = supabaseClient();
  if (sb) {
    const { data, error } = await sb.storage.from(BUCKET).createSignedUrl(photoPath, 120);
    if (error) return sendMissing(res);
    return res.redirect(data.signedUrl);
  }

  const full = path.resolve(LOCAL_DIR, photoPath);
  if (!full.startsWith(LOCAL_DIR) || !fs.existsSync(full)) return sendMissing(res);
  res.set('Cache-Control', 'private, max-age=300');
  return res.sendFile(full);
}

// Cek penyimpanan foto tanpa menyentuh database: unggah PNG 1x1, baca kembali, lalu hapus.
async function selfTest() {
  const mode = supabaseClient() ? 'supabase' : useBlob() ? 'vercel-blob' : process.env.VERCEL ? 'tmp-sementara' : 'folder-lokal';
  const result = { mode, permanen: mode !== 'tmp-sementara', simpan: false, baca: false, hapus: false };
  if (mode !== 'vercel-blob') return { ...result, catatan: 'Uji tulis-baca otomatis hanya untuk Vercel Blob.' };
  const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==', 'base64');
  const { put, get, del } = require('@vercel/blob');
  const pathname = `cek-penyimpanan/${crypto.randomBytes(8).toString('hex')}.png`;
  const t0 = Date.now();
  try {
    await put(pathname, png, { access: BLOB_ACCESS, contentType: 'image/png', addRandomSuffix: false });
    result.simpan = true;
    const r = await get(pathname, { access: BLOB_ACCESS, useCache: false });
    const chunks = [];
    for await (const c of r.stream) chunks.push(Buffer.from(c));
    result.baca = Buffer.concat(chunks).equals(png);
    await del(pathname);
    result.hapus = true;
  } catch (e) {
    result.error = e.message;
  }
  result.waktu_ms = Date.now() - t0;
  return result;
}

module.exports = { savePhoto, sendPhoto, selfTest };
