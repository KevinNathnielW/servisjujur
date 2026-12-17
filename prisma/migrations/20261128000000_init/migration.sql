-- ServisJujur · migrasi awal (PostgreSQL lokal)
-- Bagian atas dihasilkan Prisma dari prisma/schema.prisma.

-- CreateSchema
CREATE SCHEMA IF NOT EXISTS "public";

-- CreateTable
CREATE TABLE "public"."admins" (
    "admin_id" SERIAL NOT NULL,
    "full_name" VARCHAR(100) NOT NULL,
    "email" VARCHAR(120) NOT NULL,
    "password_hash" TEXT NOT NULL,
    "created_at" TIMESTAMPTZ(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "admins_pkey" PRIMARY KEY ("admin_id")
);

-- CreateTable
CREATE TABLE "public"."technicians" (
    "technician_id" SERIAL NOT NULL,
    "full_name" VARCHAR(100) NOT NULL,
    "email" VARCHAR(120) NOT NULL,
    "password_hash" TEXT NOT NULL,
    "phone" VARCHAR(20),
    "specialization" VARCHAR(100) NOT NULL,
    "status" VARCHAR(10) NOT NULL DEFAULT 'Available',
    "created_at" TIMESTAMPTZ(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "technicians_pkey" PRIMARY KEY ("technician_id")
);

-- CreateTable
CREATE TABLE "public"."customers" (
    "customer_id" SERIAL NOT NULL,
    "full_name" VARCHAR(100) NOT NULL,
    "email" VARCHAR(120) NOT NULL,
    "password_hash" TEXT NOT NULL,
    "phone" VARCHAR(20),
    "address" TEXT NOT NULL,
    "created_at" TIMESTAMPTZ(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "customers_pkey" PRIMARY KEY ("customer_id")
);

-- CreateTable
CREATE TABLE "public"."appliance_categories" (
    "category_id" SERIAL NOT NULL,
    "category_name" VARCHAR(60) NOT NULL,
    "warranty_days" INTEGER NOT NULL,

    CONSTRAINT "appliance_categories_pkey" PRIMARY KEY ("category_id")
);

-- CreateTable
CREATE TABLE "public"."customer_appliances" (
    "appliance_id" SERIAL NOT NULL,
    "customer_id" INTEGER NOT NULL,
    "category_id" INTEGER NOT NULL,
    "brand" VARCHAR(60) NOT NULL,
    "model_number" VARCHAR(60) NOT NULL,
    "serial_number" VARCHAR(80) NOT NULL,
    "created_at" TIMESTAMPTZ(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "customer_appliances_pkey" PRIMARY KEY ("appliance_id")
);

-- CreateTable
CREATE TABLE "public"."spareparts" (
    "sparepart_id" SERIAL NOT NULL,
    "sparepart_name" VARCHAR(100) NOT NULL,
    "stock_qty" INTEGER NOT NULL DEFAULT 0,
    "unit_price" DECIMAL(12,2) NOT NULL,

    CONSTRAINT "spareparts_pkey" PRIMARY KEY ("sparepart_id")
);

-- CreateTable
CREATE TABLE "public"."services" (
    "service_id" SERIAL NOT NULL,
    "appliance_id" INTEGER NOT NULL,
    "admin_id" INTEGER,
    "technician_id" INTEGER,
    "warranty_invoice_id" INTEGER,
    "complaint" TEXT NOT NULL,
    "status" VARCHAR(12) NOT NULL DEFAULT 'Pending',
    "created_at" TIMESTAMPTZ(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "assigned_date" TIMESTAMPTZ(6),
    "started_at" TIMESTAMPTZ(6),
    "completed_at" TIMESTAMPTZ(6),

    CONSTRAINT "services_pkey" PRIMARY KEY ("service_id")
);

-- CreateTable
CREATE TABLE "public"."diagnostics" (
    "diagnostic_id" SERIAL NOT NULL,
    "service_id" INTEGER NOT NULL,
    "fault_found" TEXT NOT NULL,
    "photo_proof_path" TEXT NOT NULL,
    "labor_fee" DECIMAL(12,2) NOT NULL,
    "approval_status" VARCHAR(10) NOT NULL DEFAULT 'Waiting',
    "diagnosed_at" TIMESTAMPTZ(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "responded_at" TIMESTAMPTZ(6),

    CONSTRAINT "diagnostics_pkey" PRIMARY KEY ("diagnostic_id")
);

-- CreateTable
CREATE TABLE "public"."sparepart_used" (
    "usage_id" SERIAL NOT NULL,
    "diagnostic_id" INTEGER NOT NULL,
    "sparepart_id" INTEGER NOT NULL,
    "qty_used" INTEGER NOT NULL,
    "unit_price" DECIMAL(12,2) NOT NULL,
    "subtotal" DECIMAL(14,2),

    CONSTRAINT "sparepart_used_pkey" PRIMARY KEY ("usage_id")
);

-- CreateTable
CREATE TABLE "public"."invoices" (
    "invoice_id" SERIAL NOT NULL,
    "service_id" INTEGER NOT NULL,
    "labor_fee" DECIMAL(12,2) NOT NULL,
    "parts_total_fee" DECIMAL(14,2) NOT NULL,
    "grand_total" DECIMAL(14,2),
    "payment_status" VARCHAR(10) NOT NULL DEFAULT 'Unpaid',
    "issued_at" TIMESTAMPTZ(6) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "paid_at" TIMESTAMPTZ(6),
    "warranty_start" DATE NOT NULL,
    "warranty_end" DATE NOT NULL,
    "warranty_status" VARCHAR(10) NOT NULL DEFAULT 'Active',

    CONSTRAINT "invoices_pkey" PRIMARY KEY ("invoice_id")
);

-- CreateIndex
CREATE UNIQUE INDEX "admins_email_key" ON "public"."admins"("email");

-- CreateIndex
CREATE UNIQUE INDEX "technicians_email_key" ON "public"."technicians"("email");

-- CreateIndex
CREATE UNIQUE INDEX "customers_email_key" ON "public"."customers"("email");

-- CreateIndex
CREATE UNIQUE INDEX "appliance_categories_category_name_key" ON "public"."appliance_categories"("category_name");

-- CreateIndex
CREATE UNIQUE INDEX "customer_appliances_serial_number_key" ON "public"."customer_appliances"("serial_number");

-- CreateIndex
CREATE INDEX "idx_appliances_customer" ON "public"."customer_appliances"("customer_id");

-- CreateIndex
CREATE UNIQUE INDEX "spareparts_sparepart_name_key" ON "public"."spareparts"("sparepart_name");

-- CreateIndex
CREATE INDEX "idx_services_appliance" ON "public"."services"("appliance_id");

-- CreateIndex
CREATE INDEX "idx_services_technician" ON "public"."services"("technician_id");

-- CreateIndex
CREATE UNIQUE INDEX "diagnostics_service_id_key" ON "public"."diagnostics"("service_id");

-- CreateIndex
CREATE UNIQUE INDEX "sparepart_used_diagnostic_id_sparepart_id_key" ON "public"."sparepart_used"("diagnostic_id", "sparepart_id");

-- CreateIndex
CREATE UNIQUE INDEX "invoices_service_id_key" ON "public"."invoices"("service_id");

-- AddForeignKey
ALTER TABLE "public"."customer_appliances" ADD CONSTRAINT "customer_appliances_customer_id_fkey" FOREIGN KEY ("customer_id") REFERENCES "public"."customers"("customer_id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "public"."customer_appliances" ADD CONSTRAINT "customer_appliances_category_id_fkey" FOREIGN KEY ("category_id") REFERENCES "public"."appliance_categories"("category_id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "public"."services" ADD CONSTRAINT "services_appliance_id_fkey" FOREIGN KEY ("appliance_id") REFERENCES "public"."customer_appliances"("appliance_id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "public"."services" ADD CONSTRAINT "services_admin_id_fkey" FOREIGN KEY ("admin_id") REFERENCES "public"."admins"("admin_id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "public"."services" ADD CONSTRAINT "services_technician_id_fkey" FOREIGN KEY ("technician_id") REFERENCES "public"."technicians"("technician_id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "public"."services" ADD CONSTRAINT "services_warranty_invoice_id_fkey" FOREIGN KEY ("warranty_invoice_id") REFERENCES "public"."invoices"("invoice_id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "public"."diagnostics" ADD CONSTRAINT "diagnostics_service_id_fkey" FOREIGN KEY ("service_id") REFERENCES "public"."services"("service_id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "public"."sparepart_used" ADD CONSTRAINT "sparepart_used_diagnostic_id_fkey" FOREIGN KEY ("diagnostic_id") REFERENCES "public"."diagnostics"("diagnostic_id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "public"."sparepart_used" ADD CONSTRAINT "sparepart_used_sparepart_id_fkey" FOREIGN KEY ("sparepart_id") REFERENCES "public"."spareparts"("sparepart_id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "public"."invoices" ADD CONSTRAINT "invoices_service_id_fkey" FOREIGN KEY ("service_id") REFERENCES "public"."services"("service_id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- =====================================================================
-- PRISMA TIDAK MENGELOLA bagian di bawah ini (generated column, CHECK,
-- trigger aturan bisnis BR-A…BR-G, dan view). Jangan dihapus.
-- =====================================================================

-- Generated column: nilai selalu dihitung database, tidak bisa diketik manual
ALTER TABLE "public"."sparepart_used" DROP COLUMN "subtotal";
ALTER TABLE "public"."sparepart_used"
  ADD COLUMN "subtotal" DECIMAL(14,2) GENERATED ALWAYS AS ("qty_used" * "unit_price") STORED;

ALTER TABLE "public"."invoices" DROP COLUMN "grand_total";
ALTER TABLE "public"."invoices"
  ADD COLUMN "grand_total" DECIMAL(14,2) GENERATED ALWAYS AS ("labor_fee" + "parts_total_fee") STORED;

-- CHECK constraint (nilai yang diizinkan)
ALTER TABLE "public"."technicians" ADD CONSTRAINT "technicians_status_check"
  CHECK ("status" IN ('Available', 'On Duty'));
ALTER TABLE "public"."appliance_categories" ADD CONSTRAINT "appliance_categories_warranty_days_check"
  CHECK ("warranty_days" > 0);
ALTER TABLE "public"."spareparts" ADD CONSTRAINT "spareparts_stock_qty_check" CHECK ("stock_qty" >= 0);
ALTER TABLE "public"."spareparts" ADD CONSTRAINT "spareparts_unit_price_check" CHECK ("unit_price" >= 0);
ALTER TABLE "public"."services" ADD CONSTRAINT "services_status_check"
  CHECK ("status" IN ('Pending','Assigned','Diagnosed','In Progress','Completed','Cancelled'));
ALTER TABLE "public"."diagnostics" ADD CONSTRAINT "diagnostics_labor_fee_check" CHECK ("labor_fee" >= 0);
ALTER TABLE "public"."diagnostics" ADD CONSTRAINT "diagnostics_approval_status_check"
  CHECK ("approval_status" IN ('Waiting','Approved','Rejected'));
ALTER TABLE "public"."sparepart_used" ADD CONSTRAINT "sparepart_used_qty_used_check" CHECK ("qty_used" > 0);
ALTER TABLE "public"."invoices" ADD CONSTRAINT "invoices_labor_fee_check" CHECK ("labor_fee" >= 0);
ALTER TABLE "public"."invoices" ADD CONSTRAINT "invoices_parts_total_fee_check" CHECK ("parts_total_fee" >= 0);
ALTER TABLE "public"."invoices" ADD CONSTRAINT "invoices_payment_status_check"
  CHECK ("payment_status" IN ('Unpaid','Paid'));
ALTER TABLE "public"."invoices" ADD CONSTRAINT "invoices_warranty_status_check"
  CHECK ("warranty_status" IN ('Active','Claimed','Expired'));
ALTER TABLE "public"."invoices" ADD CONSTRAINT "invoices_check" CHECK ("warranty_end" >= "warranty_start");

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
