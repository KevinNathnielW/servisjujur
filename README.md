# ServisJujur

Sistem Manajemen Jasa Servis & Perawatan Elektronik Rumah Tangga — Kelompok 6, Database Technology (LAB).

| Bagian | Stack | Path | Port |
|---|---|---|---|
| Web (server + tampilan) | Node.js, Express, EJS | `server.js`, `src/`, `views/`, `public/` | `3000` |
| Skema & migrasi | Prisma | `prisma/` | – |
| Database | PostgreSQL lokal (pgAdmin), driver `pg` | `db/` | `5432` |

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
   Ganti juga `SESSION_SECRET` dengan string acak yang panjang.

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

### Alamat lokal

| Halaman | Alamat |
|---|---|
| Beranda | http://localhost:3000 |
| Login | http://localhost:3000/login |
| Daftar akun pelanggan | http://localhost:3000/daftar |
| Prisma Studio (`npm run db:studio`) | http://localhost:5555 |

## Akun Demo

Di halaman login, **pilih peran dulu** (Pelanggan / Teknisi / Admin), lalu masukkan email dan password.
Semua akun ini berisi data contoh.

| Peran | Halaman login | Setelah masuk |
|---|---|---|
| Admin | http://localhost:3000/login?peran=admin | `/admin` |
| Teknisi | http://localhost:3000/login?peran=technician | `/teknisi` |
| Pelanggan | http://localhost:3000/login?peran=customer | `/pelanggan` |

| Peran | Email | Password | Yang bisa didemokan |
|---|---|---|---|
| Admin | `admin@servisjujur.id` | `demo1234` | Penugasan, katalog, invoice, laporan |
| Teknisi | `rina@servisjujur.id` | `demo1234` | Order Assigned → tulis diagnosa + foto |
| Teknisi | `dimas@servisjujur.id` | `demo1234` | Pemegang order #9 (mulai/selesaikan setelah disetujui) |
| Teknisi | `budi@servisjujur.id` | `demo1234` | Teknisi AC & Kulkas |
| Teknisi | `yusuf@servisjujur.id` | `demo1234` | Teknisi AC & Kulkas |
| Pelanggan | `siti@servisjujur.id` | `demo1234` | Order #9 menunggu persetujuan, riwayat AC (kerusakan berulang + klaim garansi) |
| Pelanggan | `andi@servisjujur.id` | `demo1234` | Invoice belum lunas, kulkas Pending |

## Mengubah Struktur Database

Ubah `prisma/schema.prisma`, lalu jalankan:

```powershell
npm run db:migrate:dev -- --name nama_perubahan
```

Constraint CHECK, trigger, view, dan stored procedure (`sp_tandai_lunas`, `sp_laporan_pendapatan`)
ditulis sebagai SQL di `prisma/migrations/*/migration.sql`.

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
servisjujur/
├── api/index.js            # entry untuk Vercel
├── db/
│   ├── schema.sql          # versi SQL murni: tabel, trigger, view, procedure
│   └── seed_demo.sql       # data demo (dipakai npm run db:seed)
├── prisma/
│   ├── schema.prisma       # 10 model (tabel + relasi)
│   └── migrations/         # migrasi SQL
├── public/                 # CSS, JavaScript, gambar
├── scripts/                # uji alur, reset database lokal, build Vercel
├── src/
│   ├── routes/             # public, customer, technician, admin, photo
│   ├── auth.js             # sesi login, peran, CSRF
│   ├── db.js               # koneksi PostgreSQL / PGlite, transaksi
│   ├── jadwal.js           # slot kunjungan teknisi
│   └── storage.js          # penyimpanan foto bukti
├── views/
│   ├── admin/  auth/  customer/  technician/
│   └── partials/           # potongan tampilan bersama
├── server.js               # aplikasi Express
└── package.json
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
