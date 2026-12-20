const express = require('express');
const db = require('../db');
const { requireRole, dbMessage, userError, toInt } = require('../auth');
const jadwal = require('../jadwal');

const PAYMENT_METHODS = ['Tunai', 'Transfer Bank', 'QRIS', 'E-Wallet'];

const router = express.Router();
router.use(requireRole('customer'));

const cid = (req) => req.session.user.id;

// Klaim garansi yang masih bisa dipakai untuk unit milik pelanggan ini
const ACTIVE_WARRANTIES = `
  SELECT i.invoice_id, i.warranty_end, s.service_id, a.appliance_id, a.brand, a.model_number, a.serial_number,
         d.fault_found
    FROM invoices i
    JOIN services s ON s.service_id = i.service_id
    JOIN customer_appliances a ON a.appliance_id = s.appliance_id
    LEFT JOIN diagnostics d ON d.service_id = s.service_id
   WHERE a.customer_id = $1 AND i.warranty_status = 'Active' AND i.warranty_end >= current_date
   ORDER BY i.warranty_end`;

// ---------- Dashboard ----------
router.get('/', async (req, res, next) => {
  try {
    const [counts, active, appliances, warranties, waiting] = await Promise.all([
      db.one(`
        SELECT COUNT(*) FILTER (WHERE s.status NOT IN ('Completed','Cancelled')) AS active,
               COUNT(*) FILTER (WHERE s.status = 'Completed') AS done,
               (SELECT COUNT(*) FROM customer_appliances WHERE customer_id = $1) AS units,
               (SELECT COUNT(*) FROM invoices i JOIN services s2 ON s2.service_id = i.service_id
                  JOIN customer_appliances a2 ON a2.appliance_id = s2.appliance_id
                 WHERE a2.customer_id = $1 AND i.payment_status = 'Unpaid') AS unpaid
          FROM services s JOIN customer_appliances a ON a.appliance_id = s.appliance_id
         WHERE a.customer_id = $1`, [cid(req)]),
      db.many(`
        SELECT s.service_id, s.status, s.created_at, s.complaint, a.brand, a.model_number, c.category_name,
               t.full_name AS technician_name, (s.warranty_invoice_id IS NOT NULL) AS is_claim
          FROM services s
          JOIN customer_appliances a ON a.appliance_id = s.appliance_id
          JOIN appliance_categories c ON c.category_id = a.category_id
          LEFT JOIN technicians t ON t.technician_id = s.technician_id
         WHERE a.customer_id = $1 AND s.status NOT IN ('Completed','Cancelled')
         ORDER BY s.created_at DESC`, [cid(req)]),
      db.many(`
        SELECT a.appliance_id, a.brand, a.model_number, a.serial_number, c.category_name,
               (SELECT COUNT(*) FROM services s WHERE s.appliance_id = a.appliance_id) AS service_count
          FROM customer_appliances a JOIN appliance_categories c ON c.category_id = a.category_id
         WHERE a.customer_id = $1 ORDER BY a.created_at DESC LIMIT 4`, [cid(req)]),
      db.many(ACTIVE_WARRANTIES, [cid(req)]),
      db.many(`
        SELECT s.service_id FROM services s
          JOIN customer_appliances a ON a.appliance_id = s.appliance_id
          JOIN diagnostics d ON d.service_id = s.service_id
         WHERE a.customer_id = $1 AND d.approval_status = 'Waiting' AND s.status = 'Diagnosed'`, [cid(req)]),
    ]);
    res.render('customer/dashboard', { title: 'Dashboard', counts, active, appliances, warranties, waiting });
  } catch (e) { next(e); }
});

// ---------- Unit Saya ----------
async function loadUnits(req) {
  const [units, categories, repeats] = await Promise.all([
    db.many(`
      SELECT a.*, c.category_name, c.warranty_days,
             (SELECT COUNT(*) FROM services s WHERE s.appliance_id = a.appliance_id) AS service_count,
             (SELECT MAX(s.created_at) FROM services s WHERE s.appliance_id = a.appliance_id) AS last_service
        FROM customer_appliances a JOIN appliance_categories c ON c.category_id = a.category_id
       WHERE a.customer_id = $1 ORDER BY a.created_at DESC`, [cid(req)]),
    db.many('SELECT category_id, category_name, warranty_days FROM appliance_categories ORDER BY category_name'),
    db.many('SELECT appliance_id FROM v_repeat_issues WHERE customer_id = $1', [cid(req)]),
  ]);
  return { units, categories, repeatIds: repeats.map((r) => r.appliance_id) };
}

router.get('/unit', async (req, res, next) => {
  try {
    res.render('customer/units', { title: 'Unit Saya', ...(await loadUnits(req)), values: {}, errors: {} });
  } catch (e) { next(e); }
});

router.post('/unit', async (req, res, next) => {
  const values = {
    category_id: toInt(req.body.category_id),
    brand: String(req.body.brand || '').trim(),
    model_number: String(req.body.model_number || '').trim(),
    serial_number: String(req.body.serial_number || '').trim().toUpperCase(),
  };
  const errors = {};
  if (!values.category_id) errors.category_id = 'Pilih kategori alat.';
  if (!values.brand) errors.brand = 'Merek wajib diisi.';
  if (!values.model_number) errors.model_number = 'Nomor model wajib diisi.';
  if (values.serial_number.length < 4) errors.serial_number = 'Nomor seri minimal 4 karakter (lihat label di belakang unit).';
  try {
    if (!Object.keys(errors).length) {
      await db.query(
        `INSERT INTO customer_appliances (customer_id, category_id, brand, model_number, serial_number)
         VALUES ($1, $2, $3, $4, $5)`,
        [cid(req), values.category_id, values.brand, values.model_number, values.serial_number]
      );
      req.flash('success', `Unit ${values.brand} ${values.model_number} berhasil didaftarkan.`);
      return res.redirect('/pelanggan/unit');
    }
  } catch (e) {
    if (e.code === '23505') errors.serial_number = 'Nomor seri ini sudah terdaftar di sistem.';
    else res.locals.flash = { type: 'error', msg: dbMessage(e) };
  }
  try {
    res.status(422).render('customer/units', { title: 'Unit Saya', ...(await loadUnits(req)), values, errors, openForm: true });
  } catch (e) { next(e); }
});

// ---------- Riwayat per unit (v_service_history) ----------
router.get('/unit/:id', async (req, res, next) => {
  try {
    const unit = await db.one(`
      SELECT a.*, c.category_name, c.warranty_days FROM customer_appliances a
        JOIN appliance_categories c ON c.category_id = a.category_id
       WHERE a.appliance_id = $1 AND a.customer_id = $2`, [toInt(req.params.id), cid(req)]);
    if (!unit) return res.status(404).render('error', { title: 'Unit tidak ditemukan', code: 404, message: 'Unit ini tidak ada atau bukan milik Anda.' });
    const [history, repeat] = await Promise.all([
      db.many('SELECT * FROM v_service_history WHERE serial_number = $1 AND customer_id = $2 ORDER BY created_at DESC',
        [unit.serial_number, cid(req)]),
      db.one('SELECT * FROM v_repeat_issues WHERE appliance_id = $1', [unit.appliance_id]),
    ]);
    const totalPaid = history.reduce((s, h) => s + (h.payment_status === 'Paid' ? Number(h.grand_total) : 0), 0);
    res.render('customer/history', { title: `Riwayat ${unit.brand} ${unit.model_number}`, unit, history, repeat, totalPaid });
  } catch (e) { next(e); }
});

// ---------- Buat order / klaim garansi ----------
async function loadOrderForm(req) {
  const [units, warranties, cal] = await Promise.all([
    db.many(`
      SELECT a.appliance_id, a.brand, a.model_number, a.serial_number, c.category_name,
             EXISTS (SELECT 1 FROM services s WHERE s.appliance_id = a.appliance_id
                      AND s.status NOT IN ('Completed','Cancelled')) AS has_active
        FROM customer_appliances a JOIN appliance_categories c ON c.category_id = a.category_id
       WHERE a.customer_id = $1 ORDER BY a.brand`, [cid(req)]),
    db.many(ACTIVE_WARRANTIES, [cid(req)]),
    jadwal.availability(),
  ]);
  return { units, warranties, cal };
}

router.get('/order/baru', async (req, res, next) => {
  try {
    const data = await loadOrderForm(req);
    const claim = toInt(req.query.klaim);
    const unit = toInt(req.query.unit);
    const pre = data.warranties.find((w) => w.invoice_id === claim);
    res.render('customer/order-new', {
      title: 'Buat order servis', ...data, errors: {},
      values: { appliance_id: pre ? pre.appliance_id : unit, mode: pre ? 'claim' : 'new', warranty_invoice_id: claim, complaint: '', slot: req.query.slot, technician_id: toInt(req.query.technician_id) },
    });
  } catch (e) { next(e); }
});

router.post('/order', async (req, res, next) => {
  const values = {
    appliance_id: toInt(req.body.appliance_id),
    mode: req.body.mode === 'claim' ? 'claim' : 'new',
    warranty_invoice_id: toInt(req.body.warranty_invoice_id),
    complaint: String(req.body.complaint || '').trim(),
    technician_id: toInt(req.body.technician_id),
    slot: String(req.body.slot || ''),
  };
  const errors = {};
  const visitAt = jadwal.toTimestamp(values.slot);
  if (!visitAt) errors.slot = 'Pilih tanggal dan jam kunjungan pengecekan.';
  if (!values.appliance_id) errors.appliance_id = 'Pilih unit yang akan diservis.';
  if (values.complaint.length < 10) errors.complaint = 'Jelaskan keluhan minimal 10 karakter (gejala, sejak kapan).';
  if (values.mode === 'claim' && !values.warranty_invoice_id) errors.warranty_invoice_id = 'Pilih invoice garansi yang diklaim.';
  try {
    if (!Object.keys(errors).length) {
      const own = await db.one('SELECT 1 FROM customer_appliances WHERE appliance_id = $1 AND customer_id = $2', [values.appliance_id, cid(req)]);
      if (!own) throw userError('Unit tidak ditemukan.');
      const busy = await db.one(`SELECT service_id FROM services WHERE appliance_id = $1 AND status NOT IN ('Completed','Cancelled')`, [values.appliance_id]);
      if (busy) throw userError(`Unit ini masih punya order aktif (#${busy.service_id}). Tunggu sampai selesai.`);
      const techId = values.technician_id || (await jadwal.pickTechnician(values.slot));
      if (!techId) throw userError('Semua teknisi penuh pada jam tersebut. Pilih jam lain.');
      const row = await db.one(
        `INSERT INTO services (appliance_id, complaint, warranty_invoice_id, technician_id, visit_check_at)
         VALUES ($1, $2, $3, $4, $5) RETURNING service_id`,
        [values.appliance_id, values.complaint, values.mode === 'claim' ? values.warranty_invoice_id : null, techId, visitAt]
      );
      req.flash('success', values.mode === 'claim'
        ? 'Klaim garansi diterima dan jadwal dipesan. Biaya jasa untuk order ini Rp0.'
        : 'Order dibuat dan jadwal dipesan. Admin akan mengonfirmasi teknisi.');
      return res.redirect(`/pelanggan/order/${row.service_id}`);
    }
  } catch (e) {
    res.locals.flash = { type: 'error', msg: dbMessage(e) };
  }
  try {
    res.status(422).render('customer/order-new', { title: 'Buat order servis', ...(await loadOrderForm(req)), values, errors });
  } catch (e) { next(e); }
});

// ---------- Daftar order ----------
router.get('/order', async (req, res, next) => {
  try {
    const orders = await db.many(`
      SELECT h.* FROM v_service_history h WHERE h.customer_id = $1 ORDER BY h.created_at DESC`, [cid(req)]);
    res.render('customer/orders', { title: 'Order Saya', orders });
  } catch (e) { next(e); }
});

// ---------- Detail order ----------
async function loadOrder(serviceId, customerId) {
  const order = await db.one(`
    SELECT s.*, a.brand, a.model_number, a.serial_number, a.customer_id, c.category_name, c.warranty_days,
           t.full_name AS technician_name, t.phone AS technician_phone, t.specialization
      FROM services s
      JOIN customer_appliances a ON a.appliance_id = s.appliance_id
      JOIN appliance_categories c ON c.category_id = a.category_id
      LEFT JOIN technicians t ON t.technician_id = s.technician_id
     WHERE s.service_id = $1 AND a.customer_id = $2`, [serviceId, customerId]);
  if (!order) return null;
  const [diag, invoice] = await Promise.all([
    db.one('SELECT * FROM diagnostics WHERE service_id = $1', [serviceId]),
    db.one('SELECT * FROM invoices WHERE service_id = $1', [serviceId]),
  ]);
  const parts = diag
    ? await db.many(`
        SELECT u.*, p.sparepart_name, p.unit_price AS catalog_price FROM sparepart_used u
          JOIN spareparts p ON p.sparepart_id = u.sparepart_id
         WHERE u.diagnostic_id = $1 ORDER BY p.sparepart_name`, [diag.diagnostic_id])
    : [];
  const claimOf = order.warranty_invoice_id
    ? await db.one(`SELECT i.invoice_id, i.service_id, i.warranty_end FROM invoices i WHERE i.invoice_id = $1`, [order.warranty_invoice_id])
    : null;
  return { order, diag, invoice, parts, claimOf };
}

router.get('/order/:id', async (req, res, next) => {
  try {
    const data = await loadOrder(toInt(req.params.id), cid(req));
    if (!data) return res.status(404).render('error', { title: 'Order tidak ditemukan', code: 404, message: 'Order ini tidak ada atau bukan milik Anda.' });
    const cal = data.order.technician_id ? await jadwal.availability(data.order.service_id) : null;
    res.render('customer/order-detail', { title: `Order #${data.order.service_id}`, ...data, cal, methods: PAYMENT_METHODS });
  } catch (e) { next(e); }
});

// Pilih / ubah jadwal (reschedule). Kunjungan 1 sebelum diagnosa, kunjungan 2 setelah estimasi disetujui.
router.post('/order/:id/jadwal', async (req, res) => {
  const serviceId = toInt(req.params.id);
  try {
    const at = jadwal.toTimestamp(req.body.slot);
    if (!at) throw userError('Pilih tanggal dan jam kunjungan.');
    const data = await loadOrder(serviceId, cid(req));
    if (!data) throw userError('Order tidak ditemukan.');
    const { order, diag } = data;
    let column = null;
    if (['Pending', 'Assigned'].includes(order.status)) column = 'visit_check_at';
    else if (order.status === 'Diagnosed' && diag.approval_status === 'Approved') column = 'visit_repair_at';
    if (!column) throw userError('Jadwal order ini tidak bisa diubah lagi.');
    if (!order.technician_id) throw userError('Order ini belum punya teknisi. Tunggu konfirmasi admin.');
    await db.query(`UPDATE services SET ${column} = $1 WHERE service_id = $2`, [at, serviceId]);
    req.flash('success', 'Jadwal kunjungan disimpan.');
  } catch (e) {
    req.flash('error', dbMessage(e));
  }
  res.redirect(`/pelanggan/order/${serviceId}`);
});

// Demo: pelanggan menekan "Selesai" setelah transfer/scan QRIS -> invoice langsung lunas
router.post('/order/:id/bayar/selesai', async (req, res) => {
  const serviceId = toInt(req.params.id);
  try {
    const inv = await db.one(`
      SELECT i.invoice_id FROM invoices i
        JOIN services s ON s.service_id = i.service_id
        JOIN customer_appliances a ON a.appliance_id = s.appliance_id
       WHERE i.service_id = $1 AND a.customer_id = $2 AND i.payment_status = 'Unpaid'
         AND i.payment_method IS NOT NULL`, [serviceId, cid(req)]);
    if (!inv) throw userError('Pilih metode pembayaran dulu, atau invoice sudah lunas.');
    await db.query('CALL sp_tandai_lunas($1)', [inv.invoice_id]);
    req.flash('success', 'Pembayaran selesai. Invoice lunas, terima kasih!');
  } catch (e) {
    req.flash('error', dbMessage(e));
  }
  res.redirect(`/pelanggan/order/${serviceId}`);
});

// Pelanggan memilih cara bayar. Tunai = dibayar ke teknisi di tempat, langsung lunas;
// metode lain menampilkan instruksi pembayaran (demo) dan admin yang menandai lunas.
router.post('/order/:id/bayar', async (req, res) => {
  const serviceId = toInt(req.params.id);
  const method = req.body.payment_method;
  try {
    if (!PAYMENT_METHODS.includes(method)) throw userError('Pilih metode pembayaran.');
    const r = await db.query(`
      UPDATE invoices i SET payment_method = $1
        FROM services s, customer_appliances a
       WHERE s.service_id = i.service_id AND a.appliance_id = s.appliance_id
         AND i.service_id = $2 AND a.customer_id = $3 AND i.payment_status = 'Unpaid'
      RETURNING i.invoice_id`,
      [method, serviceId, cid(req)]);
    if (!r.rowCount) throw userError('Invoice tidak ditemukan atau sudah lunas.');
    if (method === 'Tunai') {
      await db.query('CALL sp_tandai_lunas($1)', [r.rows[0].invoice_id]);
      req.flash('success', 'Pembayaran tunai diterima. Invoice lunas, terima kasih!');
    } else {
      req.flash('success', `Metode pembayaran ${method} disimpan. Ikuti instruksi pembayaran di bawah.`);
    }
  } catch (e) {
    req.flash('error', dbMessage(e));
  }
  res.redirect(`/pelanggan/order/${serviceId}`);
});

// Setujui / tolak estimasi (BR-B, BR-D) — dalam satu transaksi
router.post('/order/:id/jawab', async (req, res) => {
  const serviceId = toInt(req.params.id);
  const answer = req.body.answer === 'Approved' ? 'Approved' : req.body.answer === 'Rejected' ? 'Rejected' : null;
  try {
    if (!answer) throw userError('Pilih setujui atau tolak.');
    if (req.body.confirm !== 'yes') throw userError('Centang konfirmasi bahwa Anda sudah membaca estimasi.');
    await db.tx(async (q) => {
      const own = await q(`
        SELECT d.diagnostic_id FROM diagnostics d
          JOIN services s ON s.service_id = d.service_id
          JOIN customer_appliances a ON a.appliance_id = s.appliance_id
         WHERE s.service_id = $1 AND a.customer_id = $2 FOR UPDATE OF d`, [serviceId, cid(req)]);
      if (!own.rows[0]) throw userError('Order tidak ditemukan.');
      await q('UPDATE diagnostics SET approval_status = $1 WHERE diagnostic_id = $2', [answer, own.rows[0].diagnostic_id]);
    });
    req.flash('success', answer === 'Approved'
      ? 'Estimasi disetujui. Harga kini terkunci. Sekarang pilih jadwal kunjungan perbaikan.'
      : 'Estimasi ditolak. Order dibatalkan tanpa biaya.');
  } catch (e) {
    req.flash('error', dbMessage(e));
  }
  res.redirect(`/pelanggan/order/${serviceId}`);
});

// Batalkan order sebelum diagnosa
router.post('/order/:id/batal', async (req, res) => {
  const serviceId = toInt(req.params.id);
  try {
    const r = await db.query(`
      UPDATE services s SET status = 'Cancelled'
        FROM customer_appliances a
       WHERE a.appliance_id = s.appliance_id AND s.service_id = $1 AND a.customer_id = $2
         AND s.status IN ('Pending','Assigned')`, [serviceId, cid(req)]);
    if (!r.rowCount) throw userError('Order hanya bisa dibatalkan sebelum diagnosa.');
    req.flash('success', 'Order dibatalkan.');
  } catch (e) {
    req.flash('error', dbMessage(e));
  }
  res.redirect(`/pelanggan/order/${serviceId}`);
});

module.exports = router;
