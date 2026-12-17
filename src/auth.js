const crypto = require('crypto');

const HOME = { customer: '/pelanggan', technician: '/teknisi', admin: '/admin' };

function requireRole(role) {
  return (req, res, next) => {
    const u = req.session.user;
    if (!u) {
      // simpan pilihan booking dari halaman depan agar tidak hilang saat login
      if (req.originalUrl.startsWith('/pelanggan/order/baru?')) req.session.returnTo = req.originalUrl;
      req.flash('error', 'Silakan masuk terlebih dahulu.');
      return res.redirect('/login');
    }
    if (u.role !== role) {
      return res.status(403).render('error', {
        title: 'Akses ditolak', code: 403, message: 'Halaman ini bukan untuk peran Anda.',
      });
    }
    next();
  };
}

function safeEqual(a, b) {
  const x = Buffer.from(String(a || ''));
  const y = Buffer.from(String(b || ''));
  return x.length === y.length && crypto.timingSafeEqual(x, y);
}

// Dipasang setelah body diparse (termasuk setelah multer untuk form unggah).
function checkCsrf(req, res, next) {
  if (!safeEqual(req.body && req.body._csrf, req.session.csrf)) {
    return res.status(403).render('error', {
      title: 'Sesi formulir kedaluwarsa', code: 403, message: 'Muat ulang halaman lalu kirim formulir sekali lagi.',
    });
  }
  next();
}

// Ubah error database (termasuk RAISE EXCEPTION dari trigger) jadi pesan yang rapi.
function dbMessage(e) {
  if (!e) return 'Terjadi kesalahan.';
  if (e.code === 'P0001') return e.message.replace(/^ERROR:\s*/, '');
  if (e.code === '23505') return 'Data tersebut sudah terdaftar (harus unik).';
  if (e.code === '23514') return 'Nilai yang dimasukkan tidak valid.';
  if (e.code === '23503') return 'Data masih dipakai atau referensinya tidak ada.';
  if (e.userMessage) return e.userMessage;
  console.error(e);
  return 'Terjadi kesalahan saat menyimpan data.';
}

function userError(msg) {
  const e = new Error(msg);
  e.userMessage = msg;
  return e;
}

const toInt = (v) => {
  const n = Number.parseInt(v, 10);
  return Number.isFinite(n) ? n : null;
};

module.exports = { HOME, requireRole, checkCsrf, dbMessage, userError, toInt };
