const express = require('express');
const bcrypt = require('bcryptjs');
const db = require('../db');
const { requireRole, dbMessage, userError, toInt } = require('../auth');

const router = express.Router();
router.use(requireRole('admin'));

const money = (v) => Number(String(v ?? '').replace(/[^\d]/g, ''));

// ---------- Dashboard + laporan (F-13) ----------
router.get('/', async (req, res, next) => {
  const months = [3, 6, 12].includes(toInt(req.query.bulan)) ? toInt(req.query.bulan) : 6;
  try {
    // Bulan berjalan menurut WIB, untuk stored procedure sp_laporan_pendapatan
    const [thn, bln] = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Jakarta', year: 'numeric', month: '2-digit' })
      .format(new Date()).split('-').map(Number);
    const [kpi, byStatus, revenue, workload, repeats, recent, bulanIni] = await Promise.all([
      db.one(`
        SELECT (SELECT COALESCE(SUM(grand_total),0) FROM invoices WHERE payment_status = 'Unpaid') AS receivable,
               (SELECT COUNT(*) FROM services WHERE status = 'Pending') AS pending,
               (SELECT COUNT(*) FROM services WHERE status NOT IN ('Completed','Cancelled')) AS active,
               (SELECT COUNT(*) FROM technicians WHERE status = 'Available') AS techs_free,
               (SELECT COUNT(*) FROM technicians) AS techs_total,
               (SELECT COUNT(*) FROM spareparts WHERE stock_qty <= 3) AS low_stock`),
      db.many(`SELECT status, COUNT(*) AS n FROM services GROUP BY status`),
      db.many(`
        SELECT to_char(m, 'YYYY-MM') AS ym, m AS month_start,
               COALESCE(SUM(i.grand_total), 0) AS total,
               COALESCE(SUM(i.labor_fee), 0) AS labor,
               COALESCE(SUM(i.parts_total_fee), 0) AS parts,
               COUNT(i.invoice_id) AS invoices
          FROM generate_series(date_trunc('month', now()) - ($1::int - 1) * INTERVAL '1 month',
                               date_trunc('month', now()), INTERVAL '1 month') AS m
          LEFT JOIN invoices i ON i.payment_status = 'Paid' AND date_trunc('month', i.paid_at) = m
         GROUP BY m ORDER BY m`, [months]),
      db.many(`
        SELECT t.technician_id, t.full_name, t.specialization, t.status,
               COUNT(s.service_id) FILTER (WHERE s.status NOT IN ('Completed','Cancelled')) AS active,
               COUNT(s.service_id) FILTER (WHERE s.status = 'Completed') AS completed,
               COALESCE(SUM(i.labor_fee) FILTER (WHERE i.payment_status = 'Paid'), 0) AS labor_paid
          FROM technicians t
          LEFT JOIN services s ON s.technician_id = t.technician_id
          LEFT JOIN invoices i ON i.service_id = s.service_id
         GROUP BY t.technician_id ORDER BY completed DESC, t.full_name`),
      db.many('SELECT * FROM v_repeat_issues ORDER BY service_count_90d DESC, last_service_at DESC'),
      db.many(`
        SELECT s.service_id, s.status, s.created_at, a.brand, a.model_number, c.category_name,
               cu.full_name AS customer_name, t.full_name AS technician_name
          FROM services s
          JOIN customer_appliances a ON a.appliance_id = s.appliance_id
          JOIN appliance_categories c ON c.category_id = a.category_id
          JOIN customers cu ON cu.customer_id = a.customer_id
          LEFT JOIN technicians t ON t.technician_id = s.technician_id
         ORDER BY s.created_at DESC LIMIT 8`),
      // stored procedure dengan parameter OUT (migrasi 20261129000000)
      db.one('CALL sp_laporan_pendapatan($1, $2, NULL, NULL, NULL, NULL)', [thn, bln]),
    ]);
    kpi.revenue_month = bulanIni.o_total;
    kpi.paid_month = bulanIni.o_jumlah_invoice;
    res.render('admin/dashboard', { title: 'Dashboard Admin', kpi, byStatus, revenue, workload, repeats, recent, months });
  } catch (e) { next(e); }
});

// ---------- Katalog sparepart & kategori (F-11) ----------
router.get('/katalog', async (req, res, next) => {
  try {
    const q = String(req.query.q || '').trim();
    const [parts, categories] = await Promise.all([
      db.many(`
        SELECT p.*, (SELECT COALESCE(SUM(qty_used),0) FROM sparepart_used u WHERE u.sparepart_id = p.sparepart_id) AS used_total
          FROM spareparts p WHERE ($1 = '' OR p.sparepart_name ILIKE '%' || $1 || '%') ORDER BY p.sparepart_name`, [q]),
      db.many(`
        SELECT c.*, (SELECT COUNT(*) FROM customer_appliances a WHERE a.category_id = c.category_id) AS units
          FROM appliance_categories c ORDER BY c.category_name`),
    ]);
    res.render('admin/catalog', { title: 'Katalog & Kategori', parts, categories, q, edit: toInt(req.query.edit) });
  } catch (e) { next(e); }
});

router.post('/katalog/sparepart', async (req, res) => {
  try {
    const name = String(req.body.sparepart_name || '').trim();
    const price = money(req.body.unit_price);
    const stock = toInt(req.body.stock_qty);
    if (name.length < 3) throw userError('Nama sparepart minimal 3 karakter.');
    if (!price) throw userError('Harga resmi harus lebih dari Rp0.');
    if (stock === null || stock < 0) throw userError('Stok harus angka ≥ 0.');
    await db.query('INSERT INTO spareparts (sparepart_name, unit_price, stock_qty) VALUES ($1, $2, $3)', [name, price, stock]);
    req.flash('success', `${name} ditambahkan ke katalog.`);
  } catch (e) { req.flash('error', dbMessage(e)); }
  res.redirect('/admin/katalog');
});

router.post('/katalog/sparepart/:id', async (req, res) => {
  try {
    const price = money(req.body.unit_price);
    const stock = toInt(req.body.stock_qty);
    if (!price) throw userError('Harga resmi harus lebih dari Rp0.');
    if (stock === null || stock < 0) throw userError('Stok harus angka ≥ 0.');
    await db.query('UPDATE spareparts SET unit_price = $1, stock_qty = $2 WHERE sparepart_id = $3', [price, stock, toInt(req.params.id)]);
    req.flash('success', 'Harga & stok diperbarui. Harga yang sudah ditagih sebelumnya tidak berubah.');
  } catch (e) { req.flash('error', dbMessage(e)); }
  res.redirect('/admin/katalog');
});

router.post('/katalog/kategori', async (req, res) => {
  try {
    const name = String(req.body.category_name || '').trim();
    const days = toInt(req.body.warranty_days);
    if (name.length < 2) throw userError('Nama kategori minimal 2 karakter.');
    if (!days || days < 1 || days > 730) throw userError('Masa garansi 1–730 hari.');
    await db.query('INSERT INTO appliance_categories (category_name, warranty_days) VALUES ($1, $2)', [name, days]);
    req.flash('success', `Kategori ${name} ditambahkan.`);
  } catch (e) { req.flash('error', dbMessage(e)); }
  res.redirect('/admin/katalog#kategori');
});

router.post('/katalog/kategori/:id', async (req, res) => {
  try {
    const days = toInt(req.body.warranty_days);
    if (!days || days < 1 || days > 730) throw userError('Masa garansi 1–730 hari.');
    await db.query('UPDATE appliance_categories SET warranty_days = $1 WHERE category_id = $2', [days, toInt(req.params.id)]);
    req.flash('success', 'Masa garansi diperbarui (berlaku untuk invoice berikutnya).');
  } catch (e) { req.flash('error', dbMessage(e)); }
  res.redirect('/admin/katalog#kategori');
});

// ---------- Teknisi & penugasan (F-04) ----------
router.get('/teknisi', async (req, res, next) => {
  try {
    const [techs, pending] = await Promise.all([
      db.many(`
        SELECT t.*, (SELECT COUNT(*) FROM services s WHERE s.technician_id = t.technician_id
                      AND s.status NOT IN ('Completed','Cancelled')) AS active_orders
          FROM technicians t ORDER BY t.full_name`),
      db.many(`
        SELECT s.service_id, s.complaint, s.created_at, (s.warranty_invoice_id IS NOT NULL) AS is_claim,
               s.technician_id, s.visit_check_at,
               a.brand, a.model_number, a.serial_number, c.category_name, cu.full_name AS customer_name, cu.address
          FROM services s
          JOIN customer_appliances a ON a.appliance_id = s.appliance_id
          JOIN appliance_categories c ON c.category_id = a.category_id
          JOIN customers cu ON cu.customer_id = a.customer_id
         WHERE s.status = 'Pending' ORDER BY s.created_at`),
    ]);
    const { busy, days, slots } = await require('../jadwal').availability();
    res.render('admin/technicians', { title: 'Teknisi & Penugasan', techs, pending, busy, days: days.slice(0, 5), slots });
  } catch (e) { next(e); }
});

router.post('/teknisi', async (req, res) => {
  try {
    const name = String(req.body.full_name || '').trim();
    const email = String(req.body.email || '').trim().toLowerCase();
    const spec = String(req.body.specialization || '').trim();
    const phone = String(req.body.phone || '').trim();
    const password = String(req.body.password || '');
    if (name.length < 3) throw userError('Nama teknisi minimal 3 karakter.');
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) throw userError('Format email belum benar.');
    if (spec.length < 2) throw userError('Isi spesialisasi teknisi.');
    if (password.length < 8) throw userError('Kata sandi awal minimal 8 karakter.');
    const hash = await bcrypt.hash(password, 10);
    await db.query(
      'INSERT INTO technicians (full_name, email, password_hash, phone, specialization) VALUES ($1, $2, $3, $4, $5)',
      [name, email, hash, phone || null, spec]
    );
    req.flash('success', `Akun teknisi ${name} dibuat.`);
  } catch (e) { req.flash('error', dbMessage(e)); }
  res.redirect('/admin/teknisi');
});

router.post('/order/:id/tugaskan', async (req, res) => {
  try {
    const techId = toInt(req.body.technician_id);
    if (!techId) throw userError('Pilih teknisi.');
    await db.tx(async (q) => {
      const r = await q(
        `UPDATE services SET technician_id = $1, admin_id = $2, status = 'Assigned' WHERE service_id = $3`,
        [techId, req.session.user.id, toInt(req.params.id)]
      );
      if (!r.rowCount) throw userError('Order tidak ditemukan.');
    });
    req.flash('success', `Order #${req.params.id} ditugaskan sesuai jadwal pelanggan.`);
  } catch (e) { req.flash('error', dbMessage(e)); }
  res.redirect('/admin/teknisi');
});

router.post('/order/:id/batal', async (req, res) => {
  try {
    const r = await db.query(`UPDATE services SET status = 'Cancelled', admin_id = $1 WHERE service_id = $2 AND status = 'Pending'`,
      [req.session.user.id, toInt(req.params.id)]);
    if (!r.rowCount) throw userError('Hanya order Pending yang bisa dibatalkan admin.');
    req.flash('success', `Order #${req.params.id} dibatalkan.`);
  } catch (e) { req.flash('error', dbMessage(e)); }
  res.redirect('/admin/teknisi');
});

// ---------- Cek penyimpanan foto (diagnostik admin, tidak mengubah database) ----------
router.get('/cek-penyimpanan', async (req, res, next) => {
  try {
    res.set('Cache-Control', 'no-store');
    res.json(await require('../storage').selfTest());
  } catch (e) { next(e); }
});

// ---------- Invoice (F-08) ----------
router.get('/invoice', async (req, res, next) => {
  try {
    const filter = ['Unpaid', 'Paid'].includes(req.query.status) ? req.query.status : '';
    const [invoices, sums] = await Promise.all([
      db.many(`
        SELECT i.*, s.warranty_invoice_id, a.brand, a.model_number, c.category_name, cu.full_name AS customer_name,
               t.full_name AS technician_name,
               CASE WHEN i.warranty_status = 'Active' AND i.warranty_end < current_date THEN 'Expired' ELSE i.warranty_status END AS w_status
          FROM invoices i
          JOIN services s ON s.service_id = i.service_id
          JOIN customer_appliances a ON a.appliance_id = s.appliance_id
          JOIN appliance_categories c ON c.category_id = a.category_id
          JOIN customers cu ON cu.customer_id = a.customer_id
          LEFT JOIN technicians t ON t.technician_id = s.technician_id
         WHERE ($1 = '' OR i.payment_status = $1)
         ORDER BY (i.payment_status = 'Unpaid') DESC, i.issued_at DESC`, [filter]),
      db.one(`SELECT COALESCE(SUM(grand_total) FILTER (WHERE payment_status='Unpaid'),0) AS unpaid,
                     COALESCE(SUM(grand_total) FILTER (WHERE payment_status='Paid'),0) AS paid,
                     COUNT(*) FILTER (WHERE payment_status='Unpaid') AS unpaid_n FROM invoices`),
    ]);
    res.render('admin/invoices', { title: 'Daftar Invoice', invoices, sums, filter });
  } catch (e) { next(e); }
});

router.post('/invoice/:id/lunas', async (req, res) => {
  try {
    const id = toInt(req.params.id);
    if (!id) throw userError('Invoice tidak ditemukan.');
    await db.query('CALL sp_tandai_lunas($1)', [id]); // stored procedure (migrasi 20261129000000)
    req.flash('success', `Invoice INV-${String(req.params.id).padStart(5, '0')} ditandai lunas.`);
  } catch (e) { req.flash('error', dbMessage(e)); }
  res.redirect('/admin/invoice' + (req.body.back ? `?status=${encodeURIComponent(req.body.back)}` : ''));
});

module.exports = router;
