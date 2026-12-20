-- =====================================================================
-- ServisJujur — seed_demo.sql
-- Data demo untuk presentasi. Jalankan SETELAH schema.sql.
-- Semua akun demo memakai kata sandi: demo1234
-- =====================================================================

-- Akun -----------------------------------------------------------------
INSERT INTO admins (admin_id, full_name, email, password_hash) VALUES
  (1, 'Admin ServisJujur', 'admin@servisjujur.id', '$2a$10$hycEphy40Kn9Fgu2nGQXMOlNjpLlr15FCfhqFQoZZG/0VEJKOxyL6');

INSERT INTO technicians (technician_id, full_name, email, password_hash, phone, specialization) VALUES
  (1, 'Budi Santoso',  'budi@servisjujur.id',  '$2a$10$hycEphy40Kn9Fgu2nGQXMOlNjpLlr15FCfhqFQoZZG/0VEJKOxyL6', '0812-1111-2201', 'AC & Kulkas'),
  (2, 'Rina Lestari',  'rina@servisjujur.id',  '$2a$10$hycEphy40Kn9Fgu2nGQXMOlNjpLlr15FCfhqFQoZZG/0VEJKOxyL6', '0812-1111-2202', 'Mesin Cuci'),
  (3, 'Dimas Pratama', 'dimas@servisjujur.id', '$2a$10$hycEphy40Kn9Fgu2nGQXMOlNjpLlr15FCfhqFQoZZG/0VEJKOxyL6', '0812-1111-2203', 'TV & Elektronik'),
  (4, 'Yusuf Hakim',   'yusuf@servisjujur.id', '$2a$10$hycEphy40Kn9Fgu2nGQXMOlNjpLlr15FCfhqFQoZZG/0VEJKOxyL6', '0812-1111-2204', 'AC & Kulkas');

INSERT INTO customers (customer_id, full_name, email, password_hash, phone, address) VALUES
  (1, 'Siti Rahmawati', 'siti@servisjujur.id', '$2a$10$hycEphy40Kn9Fgu2nGQXMOlNjpLlr15FCfhqFQoZZG/0VEJKOxyL6', '0813-2222-3301', 'Jl. Kemanggisan Raya No. 19, RT 04/RW 02, Palmerah, Jakarta Barat'),
  (2, 'Andi Wijaya',    'andi@servisjujur.id', '$2a$10$hycEphy40Kn9Fgu2nGQXMOlNjpLlr15FCfhqFQoZZG/0VEJKOxyL6', '0813-2222-3302', 'Jl. Anggrek Cakra No. 7, Kebon Jeruk, Jakarta Barat');

-- Master data ----------------------------------------------------------
INSERT INTO appliance_categories (category_id, category_name, warranty_days) VALUES
  (1, 'AC', 90), (2, 'Kulkas', 90), (3, 'Mesin Cuci', 60), (4, 'TV', 60), (5, 'Dispenser', 30), (6, 'Microwave', 30);

INSERT INTO spareparts (sparepart_id, sparepart_name, stock_qty, unit_price) VALUES
  (1,  'Kapasitor AC 35µF',               12,   85000),
  (2,  'Freon R32 (per kg)',               8,  250000),
  (3,  'Sensor suhu AC (thermistor)',     10,   65000),
  (4,  'Motor kipas indoor AC',            4,  210000),
  (5,  'Thermostat kulkas',                6,  120000),
  (6,  'Kompresor kulkas 1/6 PK',          2, 1250000),
  (7,  'Karet seal pintu kulkas',          5,   95000),
  (8,  'Pompa pembuangan mesin cuci',      7,  175000),
  (9,  'Timer mesin cuci',                 6,  145000),
  (10, 'Motor pengering mesin cuci',       3,  325000),
  (11, 'Backlight LED strip TV 32"',       9,  180000),
  (12, 'Mainboard TV LED 32"',             2,  650000),
  (13, 'Power supply board TV 32"',        3,  275000),
  (14, 'Elemen pemanas dispenser',         0,   70000);

INSERT INTO customer_appliances (appliance_id, customer_id, category_id, brand, model_number, serial_number, created_at) VALUES
  (1, 1, 1, 'Daikin',    'FTKC25',   'DKN-25-0001',  now() - INTERVAL '240 days'),
  (2, 1, 2, 'Sharp',     'SJ-195',   'SHP-195-7781', now() - INTERVAL '240 days'),
  (3, 1, 4, 'LG',        '32LM550',  'LG32-55012',   now() - INTERVAL '120 days'),
  (4, 2, 3, 'Samsung',   'WA70H4000','SMG-WA70-3321',now() - INTERVAL '60 days'),
  (5, 2, 2, 'Panasonic', 'NR-BB211', 'PNS-BB-9910',  now() - INTERVAL '30 days');

-- ---------------------------------------------------------------------
-- Riwayat masa lalu (tanggal di masa lalu).
-- Trigger dimatikan SEMENTARA hanya agar tanggal historis bisa diisi;
-- data tetap konsisten dengan aturan bisnis.
-- ---------------------------------------------------------------------
ALTER TABLE services       DISABLE TRIGGER USER;
ALTER TABLE diagnostics    DISABLE TRIGGER USER;
ALTER TABLE sparepart_used DISABLE TRIGGER USER;
ALTER TABLE invoices       DISABLE TRIGGER USER;

-- S1: AC Siti, 75 hari lalu, kapasitor. Garansinya lalu DIKLAIM oleh S2.
INSERT INTO services (service_id, appliance_id, admin_id, technician_id, complaint, status, created_at, assigned_date, started_at, completed_at) VALUES
  (1, 1, 1, 1, 'AC tidak dingin, kipas outdoor kadang tidak berputar.', 'Completed',
   now() - INTERVAL '75 days', now() - INTERVAL '75 days' + INTERVAL '2 hours', now() - INTERVAL '74 days', now() - INTERVAL '74 days' + INTERVAL '3 hours');
INSERT INTO diagnostics (diagnostic_id, service_id, fault_found, photo_proof_path, labor_fee, approval_status, diagnosed_at, responded_at) VALUES
  (1, 1, 'Kapasitor kipas outdoor lemah: terukur 18µF dari spesifikasi 35µF. Tekanan freon normal 140 psi, tidak perlu isi ulang.', 'seed/kapasitor.svg', 100000, 'Approved',
   now() - INTERVAL '75 days' + INTERVAL '4 hours', now() - INTERVAL '75 days' + INTERVAL '5 hours');
INSERT INTO sparepart_used (usage_id, diagnostic_id, sparepart_id, qty_used, unit_price) VALUES (1, 1, 1, 1, 85000);
INSERT INTO invoices (invoice_id, service_id, labor_fee, parts_total_fee, payment_status, issued_at, paid_at, warranty_start, warranty_end, warranty_status) VALUES
  (1, 1, 100000, 85000, 'Paid', now() - INTERVAL '74 days', now() - INTERVAL '74 days', current_date - 74, current_date - 74 + 90, 'Claimed');

-- S2: klaim garansi S1, 20 hari lalu — jasa Rp0
INSERT INTO services (service_id, appliance_id, admin_id, technician_id, warranty_invoice_id, complaint, status, created_at, assigned_date, started_at, completed_at) VALUES
  (2, 1, 1, 1, 1, 'Kipas outdoor mati lagi, gejala sama seperti servis sebelumnya.', 'Completed',
   now() - INTERVAL '20 days', now() - INTERVAL '20 days' + INTERVAL '1 hour', now() - INTERVAL '19 days', now() - INTERVAL '19 days' + INTERVAL '2 hours');
INSERT INTO diagnostics (diagnostic_id, service_id, fault_found, photo_proof_path, labor_fee, approval_status, diagnosed_at, responded_at) VALUES
  (2, 2, 'Kapasitor pengganti cacat produksi (terukur 0µF). Diganti ulang dalam masa garansi; sambungan terminal dikencangkan.', 'seed/kapasitor.svg', 100000, 'Approved',
   now() - INTERVAL '20 days' + INTERVAL '3 hours', now() - INTERVAL '20 days' + INTERVAL '4 hours');
INSERT INTO sparepart_used (usage_id, diagnostic_id, sparepart_id, qty_used, unit_price) VALUES (2, 2, 1, 1, 85000);
INSERT INTO invoices (invoice_id, service_id, labor_fee, parts_total_fee, payment_status, issued_at, paid_at, warranty_start, warranty_end, warranty_status) VALUES
  (2, 2, 0, 85000, 'Paid', now() - INTERVAL '19 days', now() - INTERVAL '19 days', current_date - 19, current_date - 19 + 90, 'Active');

-- S3: Kulkas Siti, 200 hari lalu — garansi sudah lewat
INSERT INTO services (service_id, appliance_id, admin_id, technician_id, complaint, status, created_at, assigned_date, started_at, completed_at) VALUES
  (3, 2, 1, 4, 'Kulkas bagian bawah tidak dingin, freezer normal.', 'Completed',
   now() - INTERVAL '200 days', now() - INTERVAL '200 days' + INTERVAL '3 hours', now() - INTERVAL '199 days', now() - INTERVAL '199 days' + INTERVAL '2 hours');
INSERT INTO diagnostics (diagnostic_id, service_id, fault_found, photo_proof_path, labor_fee, approval_status, diagnosed_at, responded_at) VALUES
  (3, 3, 'Thermostat rusak: kontak tidak menutup pada setelan 4. Kompresor dan freon dalam kondisi baik.', 'seed/thermostat.svg', 90000, 'Approved',
   now() - INTERVAL '200 days' + INTERVAL '5 hours', now() - INTERVAL '200 days' + INTERVAL '6 hours');
INSERT INTO sparepart_used (usage_id, diagnostic_id, sparepart_id, qty_used, unit_price) VALUES (3, 3, 5, 1, 120000);
INSERT INTO invoices (invoice_id, service_id, labor_fee, parts_total_fee, payment_status, issued_at, paid_at, warranty_start, warranty_end, warranty_status) VALUES
  (3, 3, 90000, 120000, 'Paid', now() - INTERVAL '199 days', now() - INTERVAL '198 days', current_date - 199, current_date - 199 + 90, 'Active');

-- S4: Mesin cuci Andi, 10 hari lalu — invoice BELUM LUNAS (demo tandai lunas)
INSERT INTO services (service_id, appliance_id, admin_id, technician_id, complaint, status, created_at, assigned_date, started_at, completed_at) VALUES
  (4, 4, 1, 2, 'Air tidak terbuang setelah mencuci, muncul kode error 5C.', 'Completed',
   now() - INTERVAL '10 days', now() - INTERVAL '10 days' + INTERVAL '2 hours', now() - INTERVAL '9 days', now() - INTERVAL '8 days');
INSERT INTO diagnostics (diagnostic_id, service_id, fault_found, photo_proof_path, labor_fee, approval_status, diagnosed_at, responded_at) VALUES
  (4, 4, 'Pompa pembuangan macet: impeler tersangkut benda asing dan kumparan motor pompa hangus (resistansi tak terhingga).', 'seed/pompa.svg', 125000, 'Approved',
   now() - INTERVAL '10 days' + INTERVAL '4 hours', now() - INTERVAL '10 days' + INTERVAL '6 hours');
INSERT INTO sparepart_used (usage_id, diagnostic_id, sparepart_id, qty_used, unit_price) VALUES (4, 4, 8, 1, 175000);
INSERT INTO invoices (invoice_id, service_id, labor_fee, parts_total_fee, payment_status, issued_at, warranty_start, warranty_end, warranty_status) VALUES
  (4, 4, 125000, 175000, 'Unpaid', now() - INTERVAL '8 days', current_date - 8, current_date - 8 + 60, 'Active');

-- S5: TV Siti, 40 hari lalu — estimasi DITOLAK → Cancelled, tanpa biaya
INSERT INTO services (service_id, appliance_id, admin_id, technician_id, complaint, status, created_at, assigned_date) VALUES
  (5, 3, 1, 3, 'Gambar bergaris horizontal di sepertiga atas layar.', 'Cancelled',
   now() - INTERVAL '40 days', now() - INTERVAL '40 days' + INTERVAL '2 hours');
INSERT INTO diagnostics (diagnostic_id, service_id, fault_found, photo_proof_path, labor_fee, approval_status, diagnosed_at, responded_at) VALUES
  (5, 5, 'Mainboard bermasalah pada jalur T-CON; perlu ganti mainboard. Panel LCD tidak retak.', 'seed/mainboard.svg', 150000, 'Rejected',
   now() - INTERVAL '40 days' + INTERVAL '5 hours', now() - INTERVAL '39 days');
INSERT INTO sparepart_used (usage_id, diagnostic_id, sparepart_id, qty_used, unit_price) VALUES (5, 5, 12, 1, 650000);

-- Pendapatan bulan-bulan sebelumnya (untuk laporan) — pelanggan & unit yang sama
INSERT INTO services (service_id, appliance_id, admin_id, technician_id, complaint, status, created_at, assigned_date, started_at, completed_at) VALUES
  (6, 2, 1, 1, 'Pintu kulkas tidak rapat, banyak bunga es.', 'Completed',
   now() - INTERVAL '140 days', now() - INTERVAL '140 days', now() - INTERVAL '139 days', now() - INTERVAL '139 days'),
  (7, 1, 1, 4, 'Remote AC tidak terbaca, suhu ruangan tidak sesuai setelan.', 'Completed',
   now() - INTERVAL '110 days', now() - INTERVAL '110 days', now() - INTERVAL '109 days', now() - INTERVAL '109 days');
INSERT INTO diagnostics (diagnostic_id, service_id, fault_found, photo_proof_path, labor_fee, approval_status, diagnosed_at, responded_at) VALUES
  (6, 6, 'Karet seal pintu sobek di sisi engsel sepanjang 12 cm sehingga udara dingin bocor.', 'seed/thermostat.svg', 60000, 'Approved', now() - INTERVAL '140 days', now() - INTERVAL '140 days'),
  (7, 7, 'Sensor suhu ruangan (thermistor) membaca 9°C lebih tinggi dari termometer acuan.', 'seed/kapasitor.svg', 75000, 'Approved', now() - INTERVAL '110 days', now() - INTERVAL '110 days');
INSERT INTO sparepart_used (usage_id, diagnostic_id, sparepart_id, qty_used, unit_price) VALUES
  (6, 6, 7, 1, 95000), (7, 7, 3, 1, 65000);
INSERT INTO invoices (invoice_id, service_id, labor_fee, parts_total_fee, payment_status, issued_at, paid_at, warranty_start, warranty_end, warranty_status) VALUES
  (5, 6, 60000, 95000, 'Paid', now() - INTERVAL '139 days', now() - INTERVAL '139 days', current_date - 139, current_date - 139 + 90, 'Active'),
  (6, 7, 75000, 65000, 'Paid', now() - INTERVAL '109 days', now() - INTERVAL '108 days', current_date - 109, current_date - 109 + 90, 'Active');

-- Tandai garansi yang sudah lewat sebagai Expired
UPDATE invoices SET warranty_status = 'Expired' WHERE warranty_status = 'Active' AND warranty_end < current_date;

ALTER TABLE services       ENABLE TRIGGER USER;
ALTER TABLE diagnostics    ENABLE TRIGGER USER;
ALTER TABLE sparepart_used ENABLE TRIGGER USER;
ALTER TABLE invoices       ENABLE TRIGGER USER;

SELECT setval(pg_get_serial_sequence('admins','admin_id'),               (SELECT MAX(admin_id) FROM admins));
SELECT setval(pg_get_serial_sequence('technicians','technician_id'),     (SELECT MAX(technician_id) FROM technicians));
SELECT setval(pg_get_serial_sequence('customers','customer_id'),         (SELECT MAX(customer_id) FROM customers));
SELECT setval(pg_get_serial_sequence('appliance_categories','category_id'), (SELECT MAX(category_id) FROM appliance_categories));
SELECT setval(pg_get_serial_sequence('customer_appliances','appliance_id'), (SELECT MAX(appliance_id) FROM customer_appliances));
SELECT setval(pg_get_serial_sequence('spareparts','sparepart_id'),       (SELECT MAX(sparepart_id) FROM spareparts));
SELECT setval(pg_get_serial_sequence('services','service_id'),           (SELECT MAX(service_id) FROM services));
SELECT setval(pg_get_serial_sequence('diagnostics','diagnostic_id'),     (SELECT MAX(diagnostic_id) FROM diagnostics));
SELECT setval(pg_get_serial_sequence('sparepart_used','usage_id'),       (SELECT MAX(usage_id) FROM sparepart_used));
SELECT setval(pg_get_serial_sequence('invoices','invoice_id'),           (SELECT MAX(invoice_id) FROM invoices));

-- ---------------------------------------------------------------------
-- Order "hidup" — dibuat lewat alur normal, SEMUA trigger aktif
-- ---------------------------------------------------------------------

-- L1: Kulkas Andi, Pending → demo admin menugaskan
INSERT INTO services (appliance_id, complaint) VALUES
  (5, 'Kulkas baru 1 bulan tapi bagian chiller tidak dingin, ada bunyi klik berulang.');

-- L2: TV Siti → Assigned ke Dimas → Diagnosed, menunggu persetujuan (demo pelanggan setuju/tolak)
INSERT INTO services (appliance_id, complaint) VALUES
  (3, 'Layar gelap total tetapi suara tetap keluar. Kalau disenter, gambar samar terlihat.');
UPDATE services SET technician_id = 3, admin_id = 1, status = 'Assigned'
 WHERE service_id = (SELECT MAX(service_id) FROM services WHERE appliance_id = 3);
INSERT INTO diagnostics (service_id, fault_found, photo_proof_path, labor_fee)
SELECT MAX(service_id), 'Backlight LED strip putus: 3 dari 6 LED mati (uji dengan LED tester 3V). Mainboard dan panel normal.', 'seed/backlight.svg', 120000
  FROM services WHERE appliance_id = 3;
-- Harga 1 sengaja dikirim: trigger BR-E menggantinya dengan harga resmi Rp180.000
INSERT INTO sparepart_used (diagnostic_id, sparepart_id, qty_used, unit_price)
SELECT MAX(diagnostic_id), 11, 1, 1 FROM diagnostics;

-- L3: Mesin cuci Andi → Assigned ke Rina (demo teknisi menulis diagnosa) · juga muncul di v_repeat_issues
INSERT INTO services (appliance_id, complaint) VALUES
  (4, 'Bunyi keras saat proses pengeringan dan tabung bergetar berlebihan.');
UPDATE services SET technician_id = 2, admin_id = 1, status = 'Assigned'
 WHERE service_id = (SELECT MAX(service_id) FROM services WHERE appliance_id = 4);
