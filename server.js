require('dotenv').config();
const path = require('path');
const express = require('express');
const cookieSession = require('cookie-session');
const crypto = require('crypto');
const helpers = require('./src/helpers');
const db = require('./src/db');

const app = express();
const isProd = process.env.NODE_ENV === 'production' || !!process.env.VERCEL;

if (isProd && !process.env.SESSION_SECRET) {
  console.warn('[peringatan] SESSION_SECRET belum diatur di Environment Variables.');
}

app.set('view engine', 'ejs');
app.set('views', path.join(__dirname, 'views'));
app.set('trust proxy', 1);
app.disable('x-powered-by');

app.use(express.static(path.join(__dirname, 'public'), { maxAge: isProd ? '7d' : 0 }));
app.use(express.urlencoded({ extended: false, limit: '100kb' }));
app.use(
  cookieSession({
    name: 'sj_sess',
    keys: [process.env.SESSION_SECRET || 'dev-only-secret-ganti-di-produksi'],
    httpOnly: true,
    secure: isProd,
    sameSite: 'lax',
    maxAge: 8 * 60 * 60 * 1000,
  })
);

// Header keamanan dasar
app.use((req, res, next) => {
  res.set('X-Content-Type-Options', 'nosniff');
  res.set('X-Frame-Options', 'DENY');
  res.set('Referrer-Policy', 'same-origin');
  next();
});

// CSRF token sederhana per sesi untuk semua form POST
app.use((req, res, next) => {
  if (!req.session.csrf) req.session.csrf = crypto.randomBytes(18).toString('hex');
  res.locals.csrf = req.session.csrf;
  next();
});

// Locals untuk view + flash
app.use((req, res, next) => {
  Object.assign(res.locals, helpers);
  res.locals.user = req.session.user || null;
  res.locals.path = req.path;
  res.locals.flash = req.session.flash || null;
  req.session.flash = null;
  req.flash = (type, msg) => { req.session.flash = { type, msg }; };
  next();
});

// Form biasa (urlencoded) dicek CSRF di sini; form unggah foto dicek setelah multer.
const { checkCsrf } = require('./src/auth');
app.use((req, res, next) => {
  if (req.method === 'POST' && req.is('application/x-www-form-urlencoded')) return checkCsrf(req, res, next);
  if (req.method === 'POST' && !req.is('multipart/form-data')) return res.status(415).send('Unsupported');
  next();
});

app.use(require('./src/routes/public'));
app.use('/pelanggan', require('./src/routes/customer'));
app.use('/teknisi', require('./src/routes/technician'));
app.use('/admin', require('./src/routes/admin'));
app.use(require('./src/routes/photo'));

app.use((req, res) => {
  res.status(404).render('error', { title: 'Halaman tidak ditemukan', code: 404, message: 'Alamat yang Anda buka tidak tersedia.' });
});

// eslint-disable-next-line no-unused-vars
app.use((err, req, res, next) => {
  console.error(err);
  if (err.code === 'LIMIT_FILE_SIZE') {
    req.flash('error', 'Ukuran foto maksimal 2 MB.');
    return res.redirect(req.get('Referer') || '/');
  }
  res.status(500).render('error', { title: 'Terjadi kesalahan', code: 500, message: 'Server sedang bermasalah. Coba lagi sebentar lagi.' });
});

if (require.main === module) {
  const port = Number(process.env.PORT || 3000);
  db.ready()
    .then((d) => {
      app.listen(port, () => console.log(`ServisJujur berjalan di http://localhost:${port} (database: ${d.kind})`));
    })
    .catch((e) => {
      console.error('Gagal terhubung ke database:', e.message);
      process.exit(1);
    });
}

module.exports = app;
