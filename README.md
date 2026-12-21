# ServisJujur

Sistem Manajemen Jasa Servis & Perawatan Elektronik Rumah Tangga — Kelompok 6, Database Technology (LAB).

Stack: **Node.js + Express + EJS**, skema & migrasi **Prisma**, database **PostgreSQL lokal** (pgAdmin), driver **pg**.

## Anggota Kelompok 6

| Nama | NIM | Jurusan | GitHub | Bagian |
|---|---|---|---|---|
| Kevin Nathaniel Wijaya | 2902560202 | Computer Science | [@KevinNathnielW](https://github.com/KevinNathnielW) | Setup project, database, inti server, Admin, tampilan bersama |
| Freia Ang | 2902599570 | Computer Science | [@Frreia](https://github.com/Frreia) | Pelanggan |
| Monica Putri Meychan | 2902661403 | Computer Science | [@emmiieyyyy](https://github.com/emmiieyyyy) | Teknisi |

## Langkah-langkah Menjalankan Project

### Prasyarat

- [Node.js](https://nodejs.org) versi 22
- [PostgreSQL](https://www.postgresql.org/download/) + pgAdmin (ingat password user `postgres` saat instalasi)
- [Git](https://git-scm.com)

### Langkah

1. Clone repository dan masuk ke foldernya:

   ```powershell
   git clone https://github.com/KevinNathnielW/servisjujur.git
   cd servisjujur
   ```

2. Install dependency:

   ```powershell
   npm install
   ```

3. Buat file `.env` dari contoh yang disediakan:

   ```powershell
   copy .env.example .env
   ```

4. Buka `.env`, ganti `ISI_PASSWORD_PGADMIN` dengan password user `postgres` di pgAdmin.
   Password berkarakter khusus harus URL-encoded (`@` → `%40`, `#` → `%23`).

5. Buat database beserta tabelnya, lalu isi data demo:

   ```powershell
   npm run db:migrate
   npm run db:seed
   ```

   `db:migrate` membuat database `servisjujur_db` (kalau belum ada) beserta 10 tabel, 13 trigger, dan 2 view.
   `db:seed` mengisi data demo.

6. Jalankan aplikasi:

   ```powershell
   npm start
   ```

7. Buka **http://localhost:3000** di browser, lalu login memakai salah satu [akun demo](#akun-demo).
   Database bisa dilihat di pgAdmin (refresh *Databases*) atau lewat `npm run db:studio`.

Tanpa PostgreSQL? Lewati langkah 4, hapus baris `DATABASE_URL` di `.env`, lalu langsung `npm start`:
aplikasi otomatis memakai PGlite (PostgreSQL bawaan) dan menyiapkan tabel serta data demo sendiri.

## Akun Demo

Di halaman login, **pilih peran dulu** (Pelanggan / Teknisi / Admin), lalu masukkan email dan password.
Semua akun ini berisi data contoh.

| Peran | Email | Password | Yang bisa didemokan |
|---|---|---|---|
| Admin | `admin@servisjujur.id` | `demo1234` | Penugasan, katalog, invoice, laporan |
| Teknisi | `rina@servisjujur.id` | `demo1234` | Order Assigned → tulis diagnosa + foto |
| Teknisi | `dimas@servisjujur.id` | `demo1234` | Pemegang order #9 (mulai/selesaikan setelah disetujui) |
| Teknisi | `budi@servisjujur.id` | `demo1234` | Teknisi AC & Kulkas |
| Teknisi | `yusuf@servisjujur.id` | `demo1234` | Teknisi AC & Kulkas |
| Pelanggan | `siti@servisjujur.id` | `demo1234` | Order #9 menunggu persetujuan, riwayat AC (kerusakan berulang + klaim garansi) |
| Pelanggan | `andi@servisjujur.id` | `demo1234` | Invoice belum lunas, kulkas Pending |

## Perintah Lain

| Perintah | Fungsi |
|---|---|
| `npm run db:migrate` | Terapkan migrasi di `prisma/migrations` (aman, tidak menghapus data) |
| `npm run db:seed` | Isi data demo (`db/seed_demo.sql`) — jalankan di database kosong |
| `npm run db:reset` | **Hapus semua data**, migrasi ulang, lalu seed (untuk mengulang demo) |
| `npm run db:migrate:dev -- --name nama_perubahan` | Setelah mengubah `prisma/schema.prisma`, buat migrasi baru |
| `npm run db:studio` | Buka Prisma Studio untuk melihat/ubah data |

### Catatan skema Prisma

- `prisma/schema.prisma` mendefinisikan 10 tabel + relasi. Trigger aturan bisnis (BR-A…BR-G), CHECK constraint,
  generated column, dan view **tidak bisa ditulis di Prisma**, jadi semuanya ada di bagian bawah
  `prisma/migrations/20261128000000_init/migration.sql`. Jangan dihapus.
- `sparepart_used.subtotal` dan `invoices.grand_total` adalah generated column (read-only) — jangan diisi saat insert/update.
- Skema Prisma dan database sudah diverifikasi sinkron (`prisma migrate diff` kosong), jadi `migrate dev` tidak akan
  membuat migrasi yang mengubah trigger/generated column.
- Tanpa `DATABASE_URL`, aplikasi jatuh ke **PGlite** (PostgreSQL dalam WASM, folder `.pglite/`) yang menjalankan
  migrasi yang sama — berguna kalau PostgreSQL lokal sedang mati. Reset: `npm run pglite:reset`.

## Deploy ke Vercel (Neon Postgres)

Online di **https://servisjujur.vercel.app** — project `vin-082a/servisjujur`, fungsi di region `sin1` (Singapura).

- Database: **Neon** (DatabaseAOL) tersambung ke project dengan prefix `DATABASE`
  → `DATABASE_URL` (pooled, dipakai aplikasi) dan `DATABASE_URL_UNPOOLED` (dipakai migrasi).
- Setiap build menjalankan `scripts/vercel-build.js`: `prisma migrate deploy` ke Neon, lalu seed data demo
  **hanya jika database masih kosong** — jadi deploy ulang tidak menimpa data.
- `SESSION_SECRET` tersimpan di Environment Variables Vercel (Production & Preview).
- Deploy ulang dari folder ini: `npx vercel@48.2.0 deploy --prod --scope vin-082a`.
- Foto bukti diagnosa di Vercel disimpan di `/tmp` (sementara — bisa hilang). Untuk penyimpanan permanen,
  tambahkan Vercel Blob atau Supabase Storage (`SUPABASE_URL`, `SUPABASE_SECRET_KEY`, bucket privat `diagnosa`).
- Entry Vercel: `api/index.js` + `vercel.json` (region, rewrite ke Express, file `views/` & ikon ikut di-bundle).

## Struktur

```
prisma/schema.prisma           10 model Prisma (tabel + relasi)
prisma/migrations/…_init/      migrasi: tabel + CHECK + generated column + trigger + view
db/seed_demo.sql               data demo (dipakai `npm run db:seed`)
db/schema.sql                  versi SQL murni untuk Supabase SQL Editor (termasuk RLS)
server.js            aplikasi Express (ekspor app untuk Vercel)
src/db.js            pg Pool (produksi) / PGlite (lokal), helper transaksi
src/storage.js       foto bukti: Supabase Storage (signed URL) / folder uploads lokal
src/routes/          public, customer, technician, admin, photo
views/               15 halaman EJS
public/css/app.css   design system (ui-ux-pro-max: Trust Blue + Safety Orange, Flat + Accessible)
```

## Peta fitur PRD → halaman

| Fitur | Halaman |
|---|---|
| F-01 Login 3 peran | `/login`, `/daftar` |
| F-02 Unit | `/pelanggan/unit` |
| F-03, F-10 Order & klaim garansi | `/pelanggan/order/baru` |
| F-07, F-08 Setujui/tolak, invoice | `/pelanggan/order/:id` |
| F-09, F-12 Riwayat & kerusakan berulang | `/pelanggan/unit/:id` |
| F-04 Penugasan | `/admin/teknisi`, `/teknisi` |
| F-05 Diagnosa + foto | `/teknisi/tugas/:id` |
| F-06 Pilih sparepart | `/teknisi/tugas/:id/sparepart` |
| F-11 Katalog & kategori | `/admin/katalog` |
| F-08 Tandai lunas | `/admin/invoice` |
| F-13 Laporan | `/admin` |

## Keamanan

- Semua query memakai parameter `$1, $2…`; pelanggan/teknisi hanya mengakses data miliknya.
- Kata sandi bcrypt; sesi di cookie bertanda tangan (`httpOnly`, `secure` di produksi, `sameSite=lax`) + token CSRF di setiap form.
- Foto hanya JPG/PNG ≤ 2 MB (dicek tipe & isi file), nama acak, dilayani lewat rute berotorisasi `/foto/:id`.
- Persetujuan estimasi, mulai/selesai servis, dan penugasan berjalan dalam transaksi (`BEGIN … COMMIT`).
- Pesan error trigger (`RAISE EXCEPTION`) ditampilkan sebagai notifikasi yang rapi.
