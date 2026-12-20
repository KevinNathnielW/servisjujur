-- =====================================================================
-- ServisJujur — schema.sql
-- Sistem Manajemen Jasa Servis & Perawatan Elektronik Rumah Tangga
-- Kelompok 6 · Database Technology (LAB)
-- PostgreSQL · TEPAT 10 TABEL · trigger anti-manipulasi · 2 view
-- Jalankan di Supabase SQL Editor (atau psql) pada database kosong.
-- =====================================================================

-- ---------------------------------------------------------------------
-- BAGIAN 0 · Bersihkan (aman dijalankan ulang)
-- ---------------------------------------------------------------------
DROP VIEW  IF EXISTS v_repeat_issues;
DROP VIEW  IF EXISTS v_service_history;
DROP TABLE IF EXISTS sparepart_used CASCADE;
DROP TABLE IF EXISTS diagnostics CASCADE;
DROP TABLE IF EXISTS invoices CASCADE;
DROP TABLE IF EXISTS services CASCADE;
DROP TABLE IF EXISTS spareparts CASCADE;
DROP TABLE IF EXISTS customer_appliances CASCADE;
DROP TABLE IF EXISTS appliance_categories CASCADE;
DROP TABLE IF EXISTS customers CASCADE;
DROP TABLE IF EXISTS technicians CASCADE;
DROP TABLE IF EXISTS admins CASCADE;

-- ---------------------------------------------------------------------
-- BAGIAN 1 · Tabel (10)
-- ---------------------------------------------------------------------

-- 1. admins
CREATE TABLE admins (
  admin_id       SERIAL PRIMARY KEY,
  full_name      VARCHAR(100) NOT NULL,
  email          VARCHAR(120) NOT NULL UNIQUE,
  password_hash  TEXT NOT NULL,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 2. technicians
CREATE TABLE technicians (
  technician_id  SERIAL PRIMARY KEY,
  full_name      VARCHAR(100) NOT NULL,
  email          VARCHAR(120) NOT NULL UNIQUE,
  password_hash  TEXT NOT NULL,
  phone          VARCHAR(20),
  specialization VARCHAR(100) NOT NULL,
  status         VARCHAR(10) NOT NULL DEFAULT 'Available'
                 CHECK (status IN ('Available', 'On Duty')),
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 3. customers
CREATE TABLE customers (
  customer_id    SERIAL PRIMARY KEY,
  full_name      VARCHAR(100) NOT NULL,
  email          VARCHAR(120) NOT NULL UNIQUE,
  password_hash  TEXT NOT NULL,
  phone          VARCHAR(20),
  address        TEXT NOT NULL,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 4. appliance_categories
CREATE TABLE appliance_categories (
  category_id    SERIAL PRIMARY KEY,
  category_name  VARCHAR(60) NOT NULL UNIQUE,
  warranty_days  INTEGER NOT NULL CHECK (warranty_days > 0)
);

-- 5. customer_appliances
CREATE TABLE customer_appliances (
  appliance_id   SERIAL PRIMARY KEY,
  customer_id    INTEGER NOT NULL REFERENCES customers(customer_id) ON DELETE CASCADE,
  category_id    INTEGER NOT NULL REFERENCES appliance_categories(category_id),
  brand          VARCHAR(60) NOT NULL,
  model_number   VARCHAR(60) NOT NULL,
  serial_number  VARCHAR(80) NOT NULL UNIQUE,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 6. spareparts (katalog harga resmi)
CREATE TABLE spareparts (
  sparepart_id   SERIAL PRIMARY KEY,
  sparepart_name VARCHAR(100) NOT NULL UNIQUE,
  stock_qty      INTEGER NOT NULL DEFAULT 0 CHECK (stock_qty >= 0),
  unit_price     NUMERIC(12,2) NOT NULL CHECK (unit_price >= 0)
);

-- 7. services (order servis + penugasan teknisi)
CREATE TABLE services (
  service_id          SERIAL PRIMARY KEY,
  appliance_id        INTEGER NOT NULL REFERENCES customer_appliances(appliance_id),
  admin_id            INTEGER REFERENCES admins(admin_id),
  technician_id       INTEGER REFERENCES technicians(technician_id),
  warranty_invoice_id INTEGER,              -- FK ke invoices ditambahkan di bawah
  complaint           TEXT NOT NULL,
  status              VARCHAR(12) NOT NULL DEFAULT 'Pending'
                      CHECK (status IN ('Pending','Assigned','Diagnosed','In Progress','Completed','Cancelled')),
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  assigned_date       TIMESTAMPTZ,
  started_at          TIMESTAMPTZ,
  completed_at        TIMESTAMPTZ
);

-- 8. diagnostics (diagnosa, biaya jasa, persetujuan)
CREATE TABLE diagnostics (
  diagnostic_id    SERIAL PRIMARY KEY,
  service_id       INTEGER NOT NULL UNIQUE REFERENCES services(service_id),
  fault_found      TEXT NOT NULL,
  photo_proof_path TEXT NOT NULL,                       -- foto bukti WAJIB (BR-C)
  labor_fee        NUMERIC(12,2) NOT NULL CHECK (labor_fee >= 0),
  approval_status  VARCHAR(10) NOT NULL DEFAULT 'Waiting'
                   CHECK (approval_status IN ('Waiting','Approved','Rejected')),
  diagnosed_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  responded_at     TIMESTAMPTZ
);

-- 9. sparepart_used (sparepart yang ditagih)
CREATE TABLE sparepart_used (
  usage_id       SERIAL PRIMARY KEY,
  diagnostic_id  INTEGER NOT NULL REFERENCES diagnostics(diagnostic_id) ON DELETE CASCADE,
  sparepart_id   INTEGER NOT NULL REFERENCES spareparts(sparepart_id),
  qty_used       INTEGER NOT NULL CHECK (qty_used > 0),
  unit_price     NUMERIC(12,2) NOT NULL,                -- diisi trigger dari katalog (BR-E)
  subtotal       NUMERIC(14,2) GENERATED ALWAYS AS (qty_used * unit_price) STORED,
  UNIQUE (diagnostic_id, sparepart_id)
);

-- 10. invoices (tagihan + garansi)
CREATE TABLE invoices (
  invoice_id       SERIAL PRIMARY KEY,
  service_id       INTEGER NOT NULL UNIQUE REFERENCES services(service_id),
  labor_fee        NUMERIC(12,2) NOT NULL CHECK (labor_fee >= 0),
  parts_total_fee  NUMERIC(14,2) NOT NULL CHECK (parts_total_fee >= 0),
  grand_total      NUMERIC(14,2) GENERATED ALWAYS AS (labor_fee + parts_total_fee) STORED,
  payment_status   VARCHAR(10) NOT NULL DEFAULT 'Unpaid' CHECK (payment_status IN ('Unpaid','Paid')),
  issued_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  paid_at          TIMESTAMPTZ,
  warranty_start   DATE NOT NULL,
  warranty_end     DATE NOT NULL,
  warranty_status  VARCHAR(10) NOT NULL DEFAULT 'Active' CHECK (warranty_status IN ('Active','Claimed','Expired')),
  CHECK (warranty_end >= warranty_start)
);

ALTER TABLE services
  ADD CONSTRAINT services_warranty_invoice_fk
  FOREIGN KEY (warranty_invoice_id) REFERENCES invoices(invoice_id);

CREATE INDEX idx_services_appliance   ON services(appliance_id);
CREATE INDEX idx_services_technician  ON services(technician_id);
CREATE INDEX idx_appliances_customer  ON customer_appliances(customer_id);

-- ---------------------------------------------------------------------
-- BAGIAN 2 · BR-A — Order baru & klaim garansi
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_services_before_insert() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  inv RECORD;
BEGIN
  IF NEW.status IS DISTINCT FROM 'Pending' THEN
    RAISE EXCEPTION 'Order baru harus berstatus Pending.';
  END IF;
  NEW.technician_id := NULL;
  NEW.assigned_date := NULL;

  IF NEW.warranty_invoice_id IS NOT NULL THEN
    SELECT i.*, s.appliance_id AS inv_appliance
      INTO inv
      FROM invoices i JOIN services s ON s.service_id = i.service_id
     WHERE i.invoice_id = NEW.warranty_invoice_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Invoice garansi tidak ditemukan.';
    END IF;
    IF inv.inv_appliance <> NEW.appliance_id THEN
      RAISE EXCEPTION 'Klaim garansi ditolak: invoice tersebut milik unit lain.';
    END IF;
    IF inv.warranty_status <> 'Active' THEN
      RAISE EXCEPTION 'Klaim garansi ditolak: garansi sudah berstatus %.', inv.warranty_status;
    END IF;
    IF current_date > inv.warranty_end THEN
      RAISE EXCEPTION 'Klaim garansi ditolak: masa garansi berakhir pada %.', to_char(inv.warranty_end, 'DD-MM-YYYY');
    END IF;
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_services_before_insert
BEFORE INSERT ON services
FOR EACH ROW EXECUTE FUNCTION fn_services_before_insert();

CREATE OR REPLACE FUNCTION fn_services_after_insert() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.warranty_invoice_id IS NOT NULL THEN
    UPDATE invoices SET warranty_status = 'Claimed'
     WHERE invoice_id = NEW.warranty_invoice_id;
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_services_after_insert
AFTER INSERT ON services
FOR EACH ROW EXECUTE FUNCTION fn_services_after_insert();

-- ---------------------------------------------------------------------
-- BAGIAN 3 · BR-B + BR-G — Alur status & status teknisi
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_services_status_flow() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  ok BOOLEAN := FALSE;
  appr TEXT;
  tech_status TEXT;
BEGIN
  -- Data inti order tidak boleh diubah setelah dibuat
  IF NEW.appliance_id <> OLD.appliance_id
     OR NEW.warranty_invoice_id IS DISTINCT FROM OLD.warranty_invoice_id THEN
    RAISE EXCEPTION 'Unit dan klaim garansi pada order tidak boleh diubah.';
  END IF;

  IF NEW.technician_id IS DISTINCT FROM OLD.technician_id AND OLD.status <> 'Pending' THEN
    RAISE EXCEPTION 'Teknisi hanya bisa ditetapkan saat order masih Pending.';
  END IF;

  IF NEW.status = OLD.status THEN
    RETURN NEW;
  END IF;

  ok := (OLD.status = 'Pending'     AND NEW.status IN ('Assigned','Cancelled'))
     OR (OLD.status = 'Assigned'    AND NEW.status IN ('Diagnosed','Cancelled'))
     OR (OLD.status = 'Diagnosed'   AND NEW.status IN ('In Progress','Cancelled'))
     OR (OLD.status = 'In Progress' AND NEW.status = 'Completed');

  IF NOT ok THEN
    RAISE EXCEPTION 'Perubahan status dari % ke % tidak diizinkan.', OLD.status, NEW.status;
  END IF;

  IF NEW.status = 'Assigned' THEN
    IF NEW.technician_id IS NULL THEN
      RAISE EXCEPTION 'Pilih teknisi sebelum menugaskan order.';
    END IF;
    SELECT status INTO tech_status FROM technicians WHERE technician_id = NEW.technician_id;
    IF tech_status <> 'Available' THEN
      RAISE EXCEPTION 'Teknisi sedang On Duty. Pilih teknisi yang Available.';
    END IF;
    NEW.assigned_date := now();
  END IF;

  IF NEW.status = 'Diagnosed' THEN
    IF NOT EXISTS (SELECT 1 FROM diagnostics WHERE service_id = NEW.service_id) THEN
      RAISE EXCEPTION 'Status Diagnosed hanya bisa diberikan lewat input diagnosa.';
    END IF;
  END IF;

  IF NEW.status = 'In Progress' THEN
    SELECT approval_status INTO appr FROM diagnostics WHERE service_id = NEW.service_id;
    IF appr IS DISTINCT FROM 'Approved' THEN
      RAISE EXCEPTION 'Perbaikan belum bisa dimulai: estimasi belum disetujui pelanggan.';
    END IF;
    NEW.started_at := now();
  END IF;

  IF NEW.status = 'Completed' THEN
    NEW.completed_at := now();
  END IF;

  RETURN NEW;
END $$;

CREATE TRIGGER trg_services_status_flow
BEFORE UPDATE ON services
FOR EACH ROW EXECUTE FUNCTION fn_services_status_flow();

-- BR-F + BR-G: setelah status berubah
CREATE OR REPLACE FUNCTION fn_services_after_status() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  d RECORD;
  parts NUMERIC(14,2);
  wdays INTEGER;
BEGIN
  IF NEW.status = OLD.status THEN
    RETURN NEW;
  END IF;

  IF NEW.status = 'Assigned' THEN
    UPDATE technicians SET status = 'On Duty' WHERE technician_id = NEW.technician_id;
  END IF;

  IF NEW.status IN ('Completed','Cancelled') AND NEW.technician_id IS NOT NULL THEN
    UPDATE technicians SET status = 'Available' WHERE technician_id = NEW.technician_id;
  END IF;

  IF NEW.status = 'Completed' THEN
    SELECT * INTO d FROM diagnostics WHERE service_id = NEW.service_id;
    SELECT COALESCE(SUM(subtotal), 0) INTO parts FROM sparepart_used WHERE diagnostic_id = d.diagnostic_id;
    SELECT c.warranty_days INTO wdays
      FROM customer_appliances a JOIN appliance_categories c ON c.category_id = a.category_id
     WHERE a.appliance_id = NEW.appliance_id;

    INSERT INTO invoices (service_id, labor_fee, parts_total_fee, warranty_start, warranty_end)
    VALUES (
      NEW.service_id,
      CASE WHEN NEW.warranty_invoice_id IS NOT NULL THEN 0 ELSE d.labor_fee END,  -- klaim garansi: jasa Rp0
      parts,
      current_date,
      current_date + wdays
    );
  END IF;

  RETURN NEW;
END $$;

CREATE TRIGGER trg_services_after_status
AFTER UPDATE OF status ON services
FOR EACH ROW EXECUTE FUNCTION fn_services_after_status();

-- ---------------------------------------------------------------------
-- BAGIAN 4 · BR-C + BR-D — Diagnosa & persetujuan
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_diagnostics_before_insert() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  st TEXT;
BEGIN
  SELECT status INTO st FROM services WHERE service_id = NEW.service_id;
  IF st IS DISTINCT FROM 'Assigned' THEN
    RAISE EXCEPTION 'Diagnosa hanya bisa dibuat untuk order berstatus Assigned (sekarang: %).', COALESCE(st, '-');
  END IF;
  IF NEW.photo_proof_path IS NULL OR length(trim(NEW.photo_proof_path)) = 0 THEN
    RAISE EXCEPTION 'Foto bukti kerusakan wajib diunggah.';
  END IF;
  NEW.approval_status := 'Waiting';
  NEW.responded_at := NULL;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_diagnostics_before_insert
BEFORE INSERT ON diagnostics
FOR EACH ROW EXECUTE FUNCTION fn_diagnostics_before_insert();

CREATE OR REPLACE FUNCTION fn_diagnostics_after_insert() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  UPDATE services SET status = 'Diagnosed' WHERE service_id = NEW.service_id;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_diagnostics_after_insert
AFTER INSERT ON diagnostics
FOR EACH ROW EXECUTE FUNCTION fn_diagnostics_after_insert();

CREATE OR REPLACE FUNCTION fn_diagnostics_before_update() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  short RECORD;
BEGIN
  IF OLD.approval_status <> 'Waiting' THEN
    RAISE EXCEPTION 'Diagnosa sudah % pelanggan dan terkunci; tidak bisa diubah.',
      CASE OLD.approval_status WHEN 'Approved' THEN 'disetujui' ELSE 'ditolak' END;
  END IF;
  IF NEW.service_id <> OLD.service_id THEN
    RAISE EXCEPTION 'Diagnosa tidak bisa dipindah ke order lain.';
  END IF;

  IF NEW.approval_status <> OLD.approval_status THEN
    -- Saat pelanggan menjawab, isi diagnosa tidak boleh ikut berubah
    IF NEW.fault_found <> OLD.fault_found OR NEW.labor_fee <> OLD.labor_fee
       OR NEW.photo_proof_path <> OLD.photo_proof_path THEN
      RAISE EXCEPTION 'Isi diagnosa tidak boleh diubah bersamaan dengan persetujuan.';
    END IF;
    NEW.responded_at := now();

    IF NEW.approval_status = 'Approved' THEN
      SELECT p.sparepart_name, p.stock_qty, u.qty_used INTO short
        FROM sparepart_used u JOIN spareparts p ON p.sparepart_id = u.sparepart_id
       WHERE u.diagnostic_id = NEW.diagnostic_id AND u.qty_used > p.stock_qty
       LIMIT 1;
      IF FOUND THEN
        RAISE EXCEPTION 'Stok % tidak cukup (butuh %, tersedia %).', short.sparepart_name, short.qty_used, short.stock_qty;
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_diagnostics_before_update
BEFORE UPDATE ON diagnostics
FOR EACH ROW EXECUTE FUNCTION fn_diagnostics_before_update();

CREATE OR REPLACE FUNCTION fn_diagnostics_after_update() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.approval_status = OLD.approval_status THEN
    RETURN NEW;
  END IF;
  IF NEW.approval_status = 'Rejected' THEN
    UPDATE services SET status = 'Cancelled' WHERE service_id = NEW.service_id;
  ELSIF NEW.approval_status = 'Approved' THEN
    UPDATE spareparts p
       SET stock_qty = p.stock_qty - u.qty_used
      FROM sparepart_used u
     WHERE u.diagnostic_id = NEW.diagnostic_id AND u.sparepart_id = p.sparepart_id;
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_diagnostics_after_update
AFTER UPDATE ON diagnostics
FOR EACH ROW EXECUTE FUNCTION fn_diagnostics_after_update();

CREATE OR REPLACE FUNCTION fn_diagnostics_no_delete() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'Diagnosa adalah catatan resmi dan tidak bisa dihapus.';
END $$;

CREATE TRIGGER trg_diagnostics_no_delete
BEFORE DELETE ON diagnostics
FOR EACH ROW EXECUTE FUNCTION fn_diagnostics_no_delete();

-- ---------------------------------------------------------------------
-- BAGIAN 5 · BR-E — Harga sparepart selalu dari katalog resmi
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_sparepart_used_guard() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  appr TEXT;
  diag_id INTEGER;
BEGIN
  diag_id := CASE WHEN TG_OP = 'DELETE' THEN OLD.diagnostic_id ELSE NEW.diagnostic_id END;
  SELECT approval_status INTO appr FROM diagnostics WHERE diagnostic_id = diag_id;
  IF appr IS DISTINCT FROM 'Waiting' THEN
    RAISE EXCEPTION 'Daftar sparepart terkunci karena estimasi sudah dijawab pelanggan.';
  END IF;

  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;

  -- Harga yang dikirim aplikasi/teknisi DIABAIKAN; selalu ambil harga resmi.
  SELECT unit_price INTO NEW.unit_price FROM spareparts WHERE sparepart_id = NEW.sparepart_id;
  IF NEW.unit_price IS NULL THEN
    RAISE EXCEPTION 'Sparepart tidak ada di katalog.';
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_sparepart_used_guard
BEFORE INSERT OR UPDATE OR DELETE ON sparepart_used
FOR EACH ROW EXECUTE FUNCTION fn_sparepart_used_guard();

-- ---------------------------------------------------------------------
-- BAGIAN 6 · BR-F — Invoice tidak bisa diedit
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_invoices_before_update() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.labor_fee <> OLD.labor_fee
     OR NEW.parts_total_fee <> OLD.parts_total_fee
     OR NEW.service_id <> OLD.service_id
     OR NEW.warranty_start <> OLD.warranty_start
     OR NEW.warranty_end <> OLD.warranty_end
     OR NEW.issued_at <> OLD.issued_at THEN
    RAISE EXCEPTION 'Nominal dan masa garansi invoice tidak bisa diedit.';
  END IF;
  IF OLD.payment_status = 'Paid' AND NEW.payment_status <> 'Paid' THEN
    RAISE EXCEPTION 'Invoice yang sudah lunas tidak bisa dibatalkan.';
  END IF;
  IF OLD.payment_status = 'Unpaid' AND NEW.payment_status = 'Paid' THEN
    NEW.paid_at := now();
  END IF;
  IF OLD.warranty_status = 'Claimed' AND NEW.warranty_status <> 'Claimed' THEN
    RAISE EXCEPTION 'Garansi yang sudah diklaim tidak bisa diaktifkan lagi.';
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_invoices_before_update
BEFORE UPDATE ON invoices
FOR EACH ROW EXECUTE FUNCTION fn_invoices_before_update();

CREATE OR REPLACE FUNCTION fn_invoices_no_delete() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'Invoice adalah catatan resmi dan tidak bisa dihapus.';
END $$;

CREATE TRIGGER trg_invoices_no_delete
BEFORE DELETE ON invoices
FOR EACH ROW EXECUTE FUNCTION fn_invoices_no_delete();

-- ---------------------------------------------------------------------
-- BAGIAN 7 · View riwayat
-- ---------------------------------------------------------------------
CREATE VIEW v_service_history AS
SELECT
  s.service_id,
  a.appliance_id,
  a.customer_id,
  a.serial_number,
  a.brand,
  a.model_number,
  c.category_name,
  s.complaint,
  s.status,
  s.created_at,
  s.completed_at,
  t.full_name                         AS technician_name,
  d.fault_found,
  d.approval_status,
  d.labor_fee                         AS quoted_labor_fee,
  (SELECT string_agg(p.sparepart_name || ' ×' || u.qty_used, ', ' ORDER BY p.sparepart_name)
     FROM sparepart_used u JOIN spareparts p ON p.sparepart_id = u.sparepart_id
    WHERE u.diagnostic_id = d.diagnostic_id) AS spareparts_list,
  i.invoice_id,
  i.labor_fee                         AS billed_labor_fee,
  i.parts_total_fee,
  i.grand_total,
  i.payment_status,
  i.warranty_end,
  CASE WHEN i.invoice_id IS NULL THEN NULL
       WHEN i.warranty_status = 'Active' AND i.warranty_end < current_date THEN 'Expired'
       ELSE i.warranty_status END     AS warranty_status,
  (s.warranty_invoice_id IS NOT NULL) AS is_warranty_claim,
  s.warranty_invoice_id
FROM services s
JOIN customer_appliances a  ON a.appliance_id = s.appliance_id
JOIN appliance_categories c ON c.category_id = a.category_id
LEFT JOIN technicians t     ON t.technician_id = s.technician_id
LEFT JOIN diagnostics d     ON d.service_id = s.service_id
LEFT JOIN invoices i        ON i.service_id = s.service_id;

-- Unit yang diservis lebih dari sekali dalam 90 hari terakhir
CREATE VIEW v_repeat_issues AS
SELECT
  a.appliance_id,
  a.customer_id,
  a.serial_number,
  a.brand,
  a.model_number,
  c.category_name,
  cu.full_name             AS customer_name,
  COUNT(*)                 AS service_count_90d,
  MIN(s.created_at)        AS first_service_at,
  MAX(s.created_at)        AS last_service_at
FROM services s
JOIN customer_appliances a  ON a.appliance_id = s.appliance_id
JOIN appliance_categories c ON c.category_id = a.category_id
JOIN customers cu           ON cu.customer_id = a.customer_id
WHERE s.status <> 'Cancelled'
  AND s.created_at >= now() - INTERVAL '90 days'
GROUP BY a.appliance_id, a.customer_id, a.serial_number, a.brand, a.model_number, c.category_name, cu.full_name
HAVING COUNT(*) > 1;

-- ---------------------------------------------------------------------
-- BAGIAN 8 · Keamanan Data API Supabase (RLS + cabut akses anon)
-- Aman dijalankan di PostgreSQL biasa: dilewati jika role tidak ada.
-- ---------------------------------------------------------------------
DO $$
DECLARE
  t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['admins','technicians','customers','appliance_categories',
    'customer_appliances','spareparts','services','diagnostics','sparepart_used','invoices']
  LOOP
    EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', t);
  END LOOP;

  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    EXECUTE 'REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon';
    EXECUTE 'REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    EXECUTE 'REVOKE ALL ON ALL TABLES IN SCHEMA public FROM authenticated';
    EXECUTE 'REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM authenticated';
  END IF;
END $$;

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

-- ServisJujur · jadwal kunjungan, pilihan teknisi, dan metode pembayaran
-- Tetap 10 tabel: hanya menambah kolom.

ALTER TABLE "public"."services"
  ADD COLUMN "visit_check_at"  TIMESTAMPTZ(6),   -- kunjungan 1: cek kerusakan
  ADD COLUMN "visit_repair_at" TIMESTAMPTZ(6);   -- kunjungan 2: perbaikan

ALTER TABLE "public"."invoices"
  ADD COLUMN "payment_method" VARCHAR(20);
ALTER TABLE "public"."invoices" ADD CONSTRAINT "invoices_payment_method_check"
  CHECK ("payment_method" IN ('Tunai','Transfer Bank','QRIS','E-Wallet'));

-- BR-H: satu teknisi punya 5 slot per hari (08, 10, 13, 15, 17 WIB) = maksimal 5 kunjungan sehari
CREATE OR REPLACE FUNCTION fn_services_jadwal() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  v TIMESTAMPTZ;
BEGIN
  IF NEW.visit_repair_at IS NOT NULL AND NEW.visit_check_at IS NOT NULL
     AND NEW.visit_repair_at <= NEW.visit_check_at THEN
    RAISE EXCEPTION 'Jadwal perbaikan harus sesudah jadwal pengecekan.';
  END IF;

  FOREACH v IN ARRAY ARRAY[NEW.visit_check_at, NEW.visit_repair_at] LOOP
    CONTINUE WHEN v IS NULL OR NEW.status IN ('Completed','Cancelled');
    -- hanya periksa jadwal yang baru atau berpindah teknisi
    IF TG_OP = 'UPDATE'
       AND NEW.technician_id IS NOT DISTINCT FROM OLD.technician_id
       AND (v IS NOT DISTINCT FROM OLD.visit_check_at OR v IS NOT DISTINCT FROM OLD.visit_repair_at) THEN
      CONTINUE;
    END IF;
    IF NEW.technician_id IS NULL THEN
      RAISE EXCEPTION 'Jadwal kunjungan membutuhkan teknisi.';
    END IF;
    IF to_char(v AT TIME ZONE 'Asia/Jakarta', 'HH24:MI') NOT IN ('08:00','10:00','13:00','15:00','17:00') THEN
      RAISE EXCEPTION 'Jam kunjungan harus 08.00, 10.00, 13.00, 15.00, atau 17.00 WIB.';
    END IF;
    IF v <= now() THEN
      RAISE EXCEPTION 'Jadwal kunjungan harus di waktu yang akan datang.';
    END IF;
    PERFORM pg_advisory_xact_lock(NEW.technician_id);  -- cegah dua pelanggan merebut slot yang sama
    IF EXISTS (SELECT 1 FROM services s
                WHERE s.technician_id = NEW.technician_id
                  AND s.service_id IS DISTINCT FROM NEW.service_id
                  AND s.status NOT IN ('Completed','Cancelled')
                  AND (s.visit_check_at = v OR s.visit_repair_at = v)) THEN
      RAISE EXCEPTION 'Jadwal teknisi pada jam tersebut sudah penuh. Pilih jam lain.';
    END IF;
  END LOOP;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_services_jadwal
BEFORE INSERT OR UPDATE ON services
FOR EACH ROW EXECUTE FUNCTION fn_services_jadwal();

-- BR-A: teknisi pilihan pelanggan sekarang disimpan saat order dibuat
CREATE OR REPLACE FUNCTION fn_services_before_insert() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  inv RECORD;
BEGIN
  IF NEW.status IS DISTINCT FROM 'Pending' THEN
    RAISE EXCEPTION 'Order baru harus berstatus Pending.';
  END IF;
  NEW.assigned_date := NULL;

  IF NEW.warranty_invoice_id IS NOT NULL THEN
    SELECT i.*, s.appliance_id AS inv_appliance
      INTO inv
      FROM invoices i JOIN services s ON s.service_id = i.service_id
     WHERE i.invoice_id = NEW.warranty_invoice_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Invoice garansi tidak ditemukan.';
    END IF;
    IF inv.inv_appliance <> NEW.appliance_id THEN
      RAISE EXCEPTION 'Klaim garansi ditolak: invoice tersebut milik unit lain.';
    END IF;
    IF inv.warranty_status <> 'Active' THEN
      RAISE EXCEPTION 'Klaim garansi ditolak: garansi sudah berstatus %.', inv.warranty_status;
    END IF;
    IF current_date > inv.warranty_end THEN
      RAISE EXCEPTION 'Klaim garansi ditolak: masa garansi berakhir pada %.', to_char(inv.warranty_end, 'DD-MM-YYYY');
    END IF;
  END IF;
  RETURN NEW;
END $$;

-- BR-B + BR-G: teknisi boleh memegang beberapa order (dibatasi slot), bukan lagi "harus Available"
CREATE OR REPLACE FUNCTION fn_services_status_flow() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  ok BOOLEAN := FALSE;
  appr TEXT;
BEGIN
  IF NEW.appliance_id <> OLD.appliance_id
     OR NEW.warranty_invoice_id IS DISTINCT FROM OLD.warranty_invoice_id THEN
    RAISE EXCEPTION 'Unit dan klaim garansi pada order tidak boleh diubah.';
  END IF;

  IF NEW.technician_id IS DISTINCT FROM OLD.technician_id AND OLD.status <> 'Pending' THEN
    RAISE EXCEPTION 'Teknisi hanya bisa ditetapkan saat order masih Pending.';
  END IF;

  IF NEW.status = OLD.status THEN
    RETURN NEW;
  END IF;

  ok := (OLD.status = 'Pending'     AND NEW.status IN ('Assigned','Cancelled'))
     OR (OLD.status = 'Assigned'    AND NEW.status IN ('Diagnosed','Cancelled'))
     OR (OLD.status = 'Diagnosed'   AND NEW.status IN ('In Progress','Cancelled'))
     OR (OLD.status = 'In Progress' AND NEW.status = 'Completed');

  IF NOT ok THEN
    RAISE EXCEPTION 'Perubahan status dari % ke % tidak diizinkan.', OLD.status, NEW.status;
  END IF;

  IF NEW.status = 'Assigned' THEN
    IF NEW.technician_id IS NULL THEN
      RAISE EXCEPTION 'Pilih teknisi sebelum menugaskan order.';
    END IF;
    NEW.assigned_date := now();
  END IF;

  IF NEW.status = 'Diagnosed' THEN
    IF NOT EXISTS (SELECT 1 FROM diagnostics WHERE service_id = NEW.service_id) THEN
      RAISE EXCEPTION 'Status Diagnosed hanya bisa diberikan lewat input diagnosa.';
    END IF;
  END IF;

  IF NEW.status = 'In Progress' THEN
    SELECT approval_status INTO appr FROM diagnostics WHERE service_id = NEW.service_id;
    IF appr IS DISTINCT FROM 'Approved' THEN
      RAISE EXCEPTION 'Perbaikan belum bisa dimulai: estimasi belum disetujui pelanggan.';
    END IF;
    IF NEW.visit_repair_at IS NULL THEN
      RAISE EXCEPTION 'Perbaikan belum bisa dimulai: pelanggan belum memilih jadwal kunjungan perbaikan.';
    END IF;
    NEW.started_at := now();
  END IF;

  IF NEW.status = 'Completed' THEN
    NEW.completed_at := now();
  END IF;

  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION fn_services_after_status() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
  d RECORD;
  parts NUMERIC(14,2);
  wdays INTEGER;
BEGIN
  IF NEW.status = OLD.status THEN
    RETURN NEW;
  END IF;

  -- On Duty selama masih memegang order aktif yang sudah dikonfirmasi
  IF NEW.technician_id IS NOT NULL THEN
    UPDATE technicians t
       SET status = CASE WHEN EXISTS (SELECT 1 FROM services s
                                       WHERE s.technician_id = t.technician_id
                                         AND s.status IN ('Assigned','Diagnosed','In Progress'))
                         THEN 'On Duty' ELSE 'Available' END
     WHERE t.technician_id = NEW.technician_id;
  END IF;

  IF NEW.status = 'Completed' THEN
    SELECT * INTO d FROM diagnostics WHERE service_id = NEW.service_id;
    SELECT COALESCE(SUM(subtotal), 0) INTO parts FROM sparepart_used WHERE diagnostic_id = d.diagnostic_id;
    SELECT c.warranty_days INTO wdays
      FROM customer_appliances a JOIN appliance_categories c ON c.category_id = a.category_id
     WHERE a.appliance_id = NEW.appliance_id;

    INSERT INTO invoices (service_id, labor_fee, parts_total_fee, warranty_start, warranty_end)
    VALUES (
      NEW.service_id,
      CASE WHEN NEW.warranty_invoice_id IS NOT NULL THEN 0 ELSE d.labor_fee END,
      parts,
      current_date,
      current_date + wdays
    );
  END IF;

  RETURN NEW;
END $$;

-- BR-F: metode pembayaran hanya bisa dipilih selama invoice belum lunas
CREATE OR REPLACE FUNCTION fn_invoices_before_update() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.labor_fee <> OLD.labor_fee
     OR NEW.parts_total_fee <> OLD.parts_total_fee
     OR NEW.service_id <> OLD.service_id
     OR NEW.warranty_start <> OLD.warranty_start
     OR NEW.warranty_end <> OLD.warranty_end
     OR NEW.issued_at <> OLD.issued_at THEN
    RAISE EXCEPTION 'Nominal dan masa garansi invoice tidak bisa diedit.';
  END IF;
  IF OLD.payment_status = 'Paid' AND NEW.payment_status <> 'Paid' THEN
    RAISE EXCEPTION 'Invoice yang sudah lunas tidak bisa dibatalkan.';
  END IF;
  IF OLD.payment_status = 'Paid' AND NEW.payment_method IS DISTINCT FROM OLD.payment_method THEN
    RAISE EXCEPTION 'Metode pembayaran invoice lunas tidak bisa diubah.';
  END IF;
  IF OLD.payment_status = 'Unpaid' AND NEW.payment_status = 'Paid' THEN
    NEW.paid_at := now();
  END IF;
  IF OLD.warranty_status = 'Claimed' AND NEW.warranty_status <> 'Claimed' THEN
    RAISE EXCEPTION 'Garansi yang sudah diklaim tidak bisa diaktifkan lagi.';
  END IF;
  RETURN NEW;
END $$;

