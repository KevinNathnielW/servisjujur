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
