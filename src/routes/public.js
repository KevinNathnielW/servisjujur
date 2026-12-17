const express = require('express');
const bcrypt = require('bcryptjs');
const db = require('../db');
const { HOME, dbMessage } = require('../auth');

const router = express.Router();

const ROLE_TABLE = {
  customer:   { table: 'customers',   id: 'customer_id' },
  technician: { table: 'technicians', id: 'technician_id' },
  admin:      { table: 'admins',      id: 'admin_id' },
};
const DUMMY_HASH = '$2a$10$Y2dYEpXpNM32oohLhBc1Reixpn3KHEa5cTqfatxj4uYhtStUMFjs.' // samakan waktu respons saat email tak ada;

router.get('/', async (req, res, next) => {
  try {
    const stats = await db.one(`
      SELECT (SELECT COUNT(*) FROM spareparts) AS parts,
             (SELECT COUNT(*) FROM services WHERE status = 'Completed') AS done,
             (SELECT COUNT(*) FROM technicians) AS techs`);
    const catalog = await db.many('SELECT sparepart_name, unit_price FROM spareparts ORDER BY sparepart_name LIMIT 6');
    const [categories, team, cal] = await Promise.all([
      db.many('SELECT category_name, warranty_days FROM appliance_categories ORDER BY category_id LIMIT 4'),
      db.many(`SELECT t.technician_id, t.full_name, t.specialization,
                      (SELECT COUNT(*) FROM services s WHERE s.technician_id = t.technician_id AND s.status = 'Completed') AS done
                 FROM technicians t ORDER BY done DESC, t.full_name LIMIT 4`),
      require('../jadwal').availability(),
    ]);
    res.render('landing', { title: 'ServisJujur — Servis AC, kulkas, mesin cuci, dan TV ke rumah', stats, catalog, categories, team, cal: { ...cal, days: cal.days.slice(0, 4) } });
  } catch (e) { next(e); }
});

router.get('/login', (req, res) => {
  if (req.session.user) return res.redirect(HOME[req.session.user.role]);
  res.render('auth/login', { title: 'Masuk', role: req.query.peran || 'customer', email: '' });
});

router.post('/login', async (req, res, next) => {
  const role = ROLE_TABLE[req.body.role] ? req.body.role : 'customer';
  const email = String(req.body.email || '').trim().toLowerCase();
  const password = String(req.body.password || '');
  try {
    const { table, id } = ROLE_TABLE[role];
    const row = await db.one(`SELECT ${id} AS id, full_name, password_hash FROM ${table} WHERE lower(email) = $1`, [email]);
    const ok = await bcrypt.compare(password, row ? row.password_hash : DUMMY_HASH);
    if (!row || !ok) {
      res.locals.flash = { type: 'error', msg: 'Email atau kata sandi salah untuk peran ini.' };
      return res.status(401).render('auth/login', { title: 'Masuk', role, email });
    }
    const { csrf, returnTo } = req.session;
    req.session = { csrf, user: { id: row.id, name: row.full_name, role } };
    res.redirect(role === 'customer' && returnTo ? returnTo : HOME[role]);
  } catch (e) { next(e); }
});

router.post('/logout', (req, res) => {
  req.session = null;
  res.redirect('/');
});

router.get('/daftar', (req, res) => {
  if (req.session.user) return res.redirect(HOME[req.session.user.role]);
  res.render('auth/register', { title: 'Daftar pelanggan', values: {}, errors: {} });
});

router.post('/daftar', async (req, res) => {
  const values = {
    full_name: String(req.body.full_name || '').trim(),
    email: String(req.body.email || '').trim().toLowerCase(),
    phone: String(req.body.phone || '').trim(),
    address: String(req.body.address || '').trim(),
  };
  const password = String(req.body.password || '');
  const errors = {};
  if (values.full_name.length < 3) errors.full_name = 'Nama minimal 3 karakter.';
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(values.email)) errors.email = 'Format email belum benar.';
  if (values.phone && !/^[0-9+\-\s]{8,20}$/.test(values.phone)) errors.phone = 'Nomor telepon hanya angka, 8–20 digit.';
  if (values.address.length < 8) errors.address = 'Tulis alamat lengkap agar teknisi bisa datang.';
  if (password.length < 8) errors.password = 'Kata sandi minimal 8 karakter.';
  if (Object.keys(errors).length) {
    return res.status(422).render('auth/register', { title: 'Daftar pelanggan', values, errors });
  }
  try {
    const hash = await bcrypt.hash(password, 10);
    const row = await db.one(
      `INSERT INTO customers (full_name, email, password_hash, phone, address)
       VALUES ($1, $2, $3, $4, $5) RETURNING customer_id`,
      [values.full_name, values.email, hash, values.phone || null, values.address]
    );
    const csrf = req.session.csrf;
    req.session = { csrf, user: { id: row.customer_id, name: values.full_name, role: 'customer' } };
    req.flash('success', 'Akun berhasil dibuat. Daftarkan unit elektronik pertama Anda.');
    res.redirect('/pelanggan/unit');
  } catch (e) {
    if (e.code === '23505') errors.email = 'Email ini sudah terdaftar. Silakan masuk.';
    else res.locals.flash = { type: 'error', msg: dbMessage(e) };
    res.status(422).render('auth/register', { title: 'Daftar pelanggan', values, errors });
  }
});

module.exports = router;
