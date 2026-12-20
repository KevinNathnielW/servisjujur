// Foto bukti diagnosa hanya bisa dilihat oleh: admin, teknisi yang ditugaskan, dan pemilik unit.
const express = require('express');
const db = require('../db');
const storage = require('../storage');
const { toInt } = require('../auth');

const router = express.Router();

router.get('/foto/:diagnosticId', async (req, res, next) => {
  const u = req.session.user;
  if (!u) return res.status(401).send('Silakan masuk.');
  try {
    const row = await db.one(`
      SELECT d.photo_proof_path, s.technician_id, a.customer_id
        FROM diagnostics d
        JOIN services s ON s.service_id = d.service_id
        JOIN customer_appliances a ON a.appliance_id = s.appliance_id
       WHERE d.diagnostic_id = $1`, [toInt(req.params.diagnosticId)]);
    const allowed = row && (
      u.role === 'admin' ||
      (u.role === 'technician' && row.technician_id === u.id) ||
      (u.role === 'customer' && row.customer_id === u.id)
    );
    if (!allowed) return res.status(404).send('Foto tidak ditemukan');
    return storage.sendPhoto(res, row.photo_proof_path);
  } catch (e) { next(e); }
});

module.exports = router;
