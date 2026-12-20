-- ServisJujur · stored procedure (Physical Model)
-- 1) sp_tandai_lunas         : admin mencatat pelunasan satu invoice
-- 2) sp_laporan_pendapatan   : ringkasan pendapatan invoice lunas untuk satu bulan (parameter OUT)
-- Keduanya dipanggil aplikasi dengan CALL dari src/routes/admin.js.

CREATE OR REPLACE PROCEDURE sp_tandai_lunas(p_invoice_id INTEGER)
LANGUAGE plpgsql AS $$
DECLARE
  v_status TEXT;
BEGIN
  SELECT payment_status INTO v_status
    FROM invoices
   WHERE invoice_id = p_invoice_id
   FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Invoice INV-% tidak ditemukan.', lpad(p_invoice_id::text, 5, '0');
  END IF;
  IF v_status = 'Paid' THEN
    RAISE EXCEPTION 'Invoice INV-% sudah lunas.', lpad(p_invoice_id::text, 5, '0');
  END IF;

  -- paid_at diisi otomatis oleh trigger trg_invoices_before_update (BR-F)
  UPDATE invoices SET payment_status = 'Paid' WHERE invoice_id = p_invoice_id;
END $$;

CREATE OR REPLACE PROCEDURE sp_laporan_pendapatan(
  IN  p_tahun            INTEGER,
  IN  p_bulan            INTEGER,
  OUT o_jumlah_invoice   INTEGER,
  OUT o_total_jasa       NUMERIC,
  OUT o_total_sparepart  NUMERIC,
  OUT o_total            NUMERIC
)
LANGUAGE plpgsql AS $$
BEGIN
  IF p_bulan NOT BETWEEN 1 AND 12 THEN
    RAISE EXCEPTION 'Bulan harus 1 sampai 12 (diterima: %).', p_bulan;
  END IF;

  SELECT COUNT(*)::int,
         COALESCE(SUM(labor_fee), 0),
         COALESCE(SUM(parts_total_fee), 0),
         COALESCE(SUM(grand_total), 0)
    INTO o_jumlah_invoice, o_total_jasa, o_total_sparepart, o_total
    FROM invoices
   WHERE payment_status = 'Paid'
     AND paid_at >= make_date(p_tahun, p_bulan, 1)
     AND paid_at <  make_date(p_tahun, p_bulan, 1) + INTERVAL '1 month';
END $$;
