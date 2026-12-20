const express = require('express');
const multer = require('multer');
const db = require('../db');
const storage = require('../storage');
const { requireRole, checkCsrf, dbMessage, userError, toInt } = require('../auth');

const router = express.Router();
router.use(requireRole('technician'));

const upload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: 2 * 1024 * 1024, files: 1 },
  fileFilter: (req, file, cb) => cb(null, ['image/jpeg', 'image/png'].includes(file.mimetype)),
});

const tid = (req) => req.session.user.id;

async function loadTask(serviceId, technicianId) {
  const task = await db.one(`
    SELECT s.*, a.brand, a.model_number, a.serial_number, c.category_name,
           cu.full_name AS customer_name, cu.phone AS customer_phone, cu.address AS customer_address
      FROM services s
      JOIN customer_appliances a ON a.appliance_id = s.appliance_id
      JOIN appliance_categories c ON c.category_id = a.category_id
      JOIN customers cu ON cu.customer_id = a.customer_id
     WHERE s.service_id = $1 AND s.technician_id = $2`, [serviceId, technicianId]);
  if (!task) return null;
  const diag = await db.one('SELECT * FROM diagnostics WHERE service_id = $1', [serviceId]);
  const parts = diag
    ? await db.many(`
        SELECT u.*, p.sparepart_name, p.stock_qty FROM sparepart_used u
          JOIN spareparts p ON p.sparepart_id = u.sparepart_id
         WHERE u.diagnostic_id = $1 ORDER BY p.sparepart_name`, [diag.diagnostic_id])
    : [];
  const previous = await db.many(`
    SELECT service_id, created_at, fault_found, spareparts_list, status
      FROM v_service_history WHERE appliance_id = $1 AND service_id <> $2
     ORDER BY created_at DESC LIMIT 5`, [task.appliance_id, serviceId]);
  return { task, diag, parts, previous };
}

const notFound = (res) => res.status(404).render('error', {
  title: 'Tugas tidak ditemukan', code: 404, message: 'Order ini tidak ditugaskan kepada Anda.',
});

// ---------- Daftar tugas ----------
router.get('/', async (req, res, next) => {
  try {
    const [me, tasks] = await Promise.all([
      db.one('SELECT full_name, specialization, status FROM technicians WHERE technician_id = $1', [tid(req)]),
      db.many(`
        SELECT s.service_id, s.status, s.complaint, s.assigned_date, s.created_at, s.completed_at,
               s.visit_check_at, s.visit_repair_at,
               (s.warranty_invoice_id IS NOT NULL) AS is_claim,
               a.brand, a.model_number, a.serial_number, c.category_name,
               cu.full_name AS customer_name, cu.address AS customer_address,
               d.approval_status
          FROM services s
          JOIN customer_appliances a ON a.appliance_id = s.appliance_id
          JOIN appliance_categories c ON c.category_id = a.category_id
          JOIN customers cu ON cu.customer_id = a.customer_id
          LEFT JOIN diagnostics d ON d.service_id = s.service_id
         WHERE s.technician_id = $1
         ORDER BY CASE s.status WHEN 'Assigned' THEN 1 WHEN 'In Progress' THEN 2 WHEN 'Diagnosed' THEN 3 ELSE 9 END,
                  s.assigned_date DESC`, [tid(req)]),
    ]);
    const active = tasks.filter((t) => !['Completed', 'Cancelled'].includes(t.status));
    const done = tasks.filter((t) => ['Completed', 'Cancelled'].includes(t.status));
    res.render('technician/tasks', { title: 'Daftar Tugas', me, active, done });
  } catch (e) { next(e); }
});

// ---------- Form diagnosa ----------
router.get('/tugas/:id', async (req, res, next) => {
  try {
    const data = await loadTask(toInt(req.params.id), tid(req));
    if (!data) return notFound(res);
    res.render('technician/diagnose', { title: `Tugas #${data.task.service_id}`, ...data, errors: {}, values: {} });
  } catch (e) { next(e); }
});

router.post('/tugas/:id/diagnosa', upload.single('photo'), checkCsrf, async (req, res, next) => {
  const serviceId = toInt(req.params.id);
  const values = {
    fault_found: String(req.body.fault_found || '').trim(),
    labor_fee: Number(String(req.body.labor_fee || '').replace(/[^\d]/g, '')),
  };
  const errors = {};
  try {
    const data = await loadTask(serviceId, tid(req));
    if (!data) return notFound(res);
    const editing = !!data.diag;

    if (values.fault_found.length < 15) errors.fault_found = 'Tulis diagnosa minimal 15 karakter: komponen yang rusak dan penyebabnya.';
    if (!Number.isFinite(values.labor_fee) || values.labor_fee < 0) errors.labor_fee = 'Biaya jasa harus angka ≥ 0.';
    if (values.labor_fee > 10000000) errors.labor_fee = 'Biaya jasa di atas Rp10.000.000 — periksa kembali.';
    if (!req.file && !editing) errors.photo = 'Foto bukti kerusakan wajib diunggah (JPG/PNG, maks. 2 MB).';

    if (Object.keys(errors).length) {
      return res.status(422).render('technician/diagnose', { title: `Tugas #${serviceId}`, ...data, errors, values });
    }

    try {
      const photoPath = req.file ? await storage.savePhoto(req.file, serviceId) : null;
      if (editing) {
        await db.query(
          `UPDATE diagnostics SET fault_found = $1, labor_fee = $2, photo_proof_path = COALESCE($3, photo_proof_path)
            WHERE diagnostic_id = $4`,
          [values.fault_found, values.labor_fee, photoPath, data.diag.diagnostic_id]
        );
        req.flash('success', 'Diagnosa diperbarui.');
      } else {
        await db.query(
          `INSERT INTO diagnostics (service_id, fault_found, photo_proof_path, labor_fee) VALUES ($1, $2, $3, $4)`,
          [serviceId, values.fault_found, photoPath, values.labor_fee]
        );
        req.flash('success', 'Diagnosa tersimpan. Tambahkan sparepart dari katalog bila diperlukan.');
      }
      return res.redirect(`/teknisi/tugas/${serviceId}/sparepart`);
    } catch (e) {
      res.locals.flash = { type: 'error', msg: e.userMessage || (e.code ? dbMessage(e) : e.message) };
      return res.status(422).render('technician/diagnose', { title: `Tugas #${serviceId}`, ...data, errors, values });
    }
  } catch (e) { next(e); }
});

// ---------- Pilih sparepart dari katalog ----------
router.get('/tugas/:id/sparepart', async (req, res, next) => {
  try {
    const data = await loadTask(toInt(req.params.id), tid(req));
    if (!data) return notFound(res);
    if (!data.diag) {
      req.flash('error', 'Isi diagnosa terlebih dahulu.');
      return res.redirect(`/teknisi/tugas/${data.task.service_id}`);
    }
    const q = String(req.query.q || '').trim();
    const catalog = await db.many(
      `SELECT * FROM spareparts WHERE ($1 = '' OR sparepart_name ILIKE '%' || $1 || '%') ORDER BY sparepart_name`, [q]);
    res.render('technician/parts', { title: `Sparepart · Tugas #${data.task.service_id}`, ...data, catalog, q });
  } catch (e) { next(e); }
});

router.post('/tugas/:id/sparepart', async (req, res) => {
  const serviceId = toInt(req.params.id);
  try {
    const data = await loadTask(serviceId, tid(req));
    if (!data || !data.diag) throw userError('Tugas atau diagnosa tidak ditemukan.');
    const sparepartId = toInt(req.body.sparepart_id);
    const qty = toInt(req.body.qty_used);
    if (!sparepartId) throw userError('Pilih sparepart.');
    if (!qty || qty < 1 || qty > 50) throw userError('Jumlah harus 1–50.');
    // unit_price sengaja dikirim 0: trigger BR-E akan menggantinya dengan harga resmi katalog.
    await db.query(
      `INSERT INTO sparepart_used (diagnostic_id, sparepart_id, qty_used, unit_price) VALUES ($1, $2, $3, 0)
       ON CONFLICT (diagnostic_id, sparepart_id) DO UPDATE SET qty_used = sparepart_used.qty_used + EXCLUDED.qty_used`,
      [data.diag.diagnostic_id, sparepartId, qty]
    );
    req.flash('success', 'Sparepart ditambahkan dengan harga resmi katalog.');
  } catch (e) {
    req.flash('error', dbMessage(e));
  }
  res.redirect(`/teknisi/tugas/${serviceId}/sparepart`);
});

router.post('/tugas/:id/sparepart/:usage/hapus', async (req, res) => {
  const serviceId = toInt(req.params.id);
  try {
    const data = await loadTask(serviceId, tid(req));
    if (!data || !data.diag) throw userError('Tugas tidak ditemukan.');
    await db.query('DELETE FROM sparepart_used WHERE usage_id = $1 AND diagnostic_id = $2',
      [toInt(req.params.usage), data.diag.diagnostic_id]);
    req.flash('success', 'Sparepart dihapus dari estimasi.');
  } catch (e) {
    req.flash('error', dbMessage(e));
  }
  res.redirect(`/teknisi/tugas/${serviceId}/sparepart`);
});

// ---------- Update status pekerjaan ----------
router.post('/tugas/:id/status', async (req, res) => {
  const serviceId = toInt(req.params.id);
  const next = req.body.to === 'Completed' ? 'Completed' : req.body.to === 'In Progress' ? 'In Progress' : null;
  try {
    if (!next) throw userError('Status tidak dikenal.');
    await db.tx(async (q) => {
      const r = await q('UPDATE services SET status = $1 WHERE service_id = $2 AND technician_id = $3',
        [next, serviceId, tid(req)]);
      if (!r.rowCount) throw userError('Tugas tidak ditemukan.');
    });
    req.flash('success', next === 'Completed'
      ? 'Servis selesai. Invoice dibuat otomatis dan garansi mulai berlaku.'
      : 'Perbaikan dimulai.');
  } catch (e) {
    req.flash('error', dbMessage(e));
  }
  res.redirect(`/teknisi/tugas/${serviceId}`);
});

module.exports = router;
