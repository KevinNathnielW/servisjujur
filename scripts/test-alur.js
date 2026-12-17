// Uji alur booking → 2 kunjungan → bayar, di database PGlite sementara (data asli tidak disentuh).
// Jalankan: node scripts/test-alur.js
const assert = require('assert');
const os = require('os');
const path = require('path');
process.env.DATABASE_URL = '';   // dotenv tidak menimpa variabel yang sudah ada
process.env.BLOB_STORE_ID = '';
process.env.BLOB_READ_WRITE_TOKEN = '';
process.env.SUPABASE_URL = '';
process.env.PGLITE_DIR = path.join(os.tmpdir(), 'sj-test-' + Date.now());
const app = require('../server');
const jadwal = require('../src/jadwal');

let base;
function client() {
  let cookie = '';
  const req = async (url, opts = {}) => {
    const r = await fetch(base + url, { ...opts, redirect: 'manual', headers: { ...(opts.headers || {}), cookie } });
    const set = r.headers.getSetCookie();
    if (set.length) cookie = set.map((c) => c.split(';')[0]).join('; ');
    return r.status >= 300 && r.status < 400 ? req(r.headers.get('location')) : { status: r.status, html: await r.text(), url };
  };
  const token = async (url) => (await req(url)).html.match(/name="_csrf" value="([^"]+)"/)[1];
  const post = async (url, body, from = '/') => req(url, {
    method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ _csrf: await token(from), ...body }).toString(),
  });
  const flash = (r) => (r.html.match(/class="flash[^>]*>[\s\S]*?<span>([^<]*)/) || [])[1] || '';
  const login = async (role, email) => { const r = await post('/login', { role, email, password: 'demo1234' }, '/login'); assert.strictEqual(r.status, 200, 'login ' + email); };
  return { req, post, flash, login, token };
}

(async () => {
  const server = app.listen(Number(process.env.TAHAN_DI_PORT) || 0); // TAHAN_DI_PORT=3101: berhenti di invoice QRIS untuk dicek di browser
  base = `http://127.0.0.1:${server.address().port}`;
  const tamu = client(), siti = client(), andi = client(), admin = client();

  const landing = await tamu.req('/');
  assert.strictEqual(landing.status, 200, 'landing');
  assert.ok(landing.html.includes('Booking kunjungan'));

  // pilihan jadwal dari halaman depan tetap ada setelah login
  await siti.req('/pelanggan/order/baru?technician_id=1&slot=x');
  const back = await siti.post('/login', { role: 'customer', email: 'siti@servisjujur.id', password: 'demo1234' }, '/login');
  assert.strictEqual(back.url, '/pelanggan/order/baru?technician_id=1&slot=x', 'kembali ke booking');
  await andi.login('customer', 'andi@servisjujur.id');
  await admin.login('admin', 'admin@servisjujur.id');

  const { days } = await jadwal.availability();
  const cek = `${days[1].date} 08:00`, perbaikan = `${days[3].date} 10:00`, lain = `${days[2].date} 13:00`;

  // pelanggan memilih teknisi 1 (Budi) + jadwal cek
  const form = await siti.req('/pelanggan/order/baru');
  assert.ok(form.html.includes('class="cal-grid"'), 'kalender tampil');
  let r = await siti.post('/pelanggan/order', { mode: 'new', appliance_id: '2', complaint: 'Kulkas tidak dingin sejak kemarin.', technician_id: '1', slot: cek }, '/pelanggan');
  const id = Number(r.url.split('/').pop());
  assert.ok(id > 0, 'order dibuat: ' + siti.flash(r));

  // slot yang sama untuk teknisi yang sama ditolak database
  r = await siti.post('/pelanggan/order', { mode: 'new', appliance_id: '1', complaint: 'AC meneteskan air di dalam rumah.', technician_id: '1', slot: cek }, '/pelanggan');
  assert.match(r.html, /sudah penuh/, 'slot dobel ditolak: ' + siti.flash(r));

  // "bebas" memilih teknisi lain
  r = await andi.post('/pelanggan/order', { mode: 'new', appliance_id: '3', complaint: 'Unit milik orang lain.', slot: cek }, '/pelanggan');
  assert.match(r.html, /Unit tidak ditemukan/);

  // reschedule sebelum diagnosa
  r = await siti.post(`/pelanggan/order/${id}/jadwal`, { slot: lain }, '/pelanggan');
  assert.match(siti.flash(r), /disimpan/, 'reschedule cek');
  r = await siti.post(`/pelanggan/order/${id}/jadwal`, { slot: cek }, '/pelanggan');
  assert.match(siti.flash(r), /disimpan/);

  r = await admin.post(`/admin/order/${id}/tugaskan`, { technician_id: '1' }, '/admin/teknisi');
  assert.match(admin.flash(r), /ditugaskan/, 'konfirmasi admin: ' + admin.flash(r));

  const budi = client();
  await budi.login('technician', 'budi@servisjujur.id');
  const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==', 'base64');
  const fd = new FormData();
  fd.append('_csrf', await budi.token('/teknisi'));
  fd.append('fault_found', 'Thermostat tidak menutup pada setelan 3.');
  fd.append('labor_fee', '90000');
  fd.append('photo', new Blob([png], { type: 'image/png' }), 'bukti.png');
  r = await budi.req(`/teknisi/tugas/${id}/diagnosa`, { method: 'POST', body: fd });
  assert.match(budi.flash(r), /tersimpan/, 'diagnosa: ' + budi.flash(r));

  r = await siti.post(`/pelanggan/order/${id}/jawab`, { answer: 'Approved', confirm: 'yes' }, '/pelanggan');
  assert.match(siti.flash(r), /disetujui/);

  // belum ada jadwal perbaikan -> tidak bisa mulai
  r = await budi.post(`/teknisi/tugas/${id}/status`, { to: 'In Progress' }, '/teknisi');
  assert.match(budi.flash(r), /jadwal kunjungan perbaikan/);
  // jadwal perbaikan harus sesudah jadwal cek
  r = await siti.post(`/pelanggan/order/${id}/jadwal`, { slot: `${days[0].date} 08:00` }, '/pelanggan');
  assert.match(siti.flash(r), /sesudah jadwal pengecekan/);
  r = await siti.post(`/pelanggan/order/${id}/jadwal`, { slot: perbaikan }, '/pelanggan');
  assert.match(siti.flash(r), /disimpan/, 'jadwal perbaikan: ' + siti.flash(r));

  r = await budi.post(`/teknisi/tugas/${id}/status`, { to: 'In Progress' }, '/teknisi');
  assert.match(budi.flash(r), /Perbaikan dimulai/, budi.flash(r));
  r = await budi.post(`/teknisi/tugas/${id}/status`, { to: 'Completed' }, '/teknisi');
  assert.match(budi.flash(r), /Invoice dibuat/);

  r = await siti.post(`/pelanggan/order/${id}/bayar`, { payment_method: 'QRIS' }, '/pelanggan');
  assert.match(siti.flash(r), /QRIS disimpan/, 'metode bayar: ' + siti.flash(r));
  assert.match(r.html, /Kode QRIS demo/, 'QRIS tampil');
  if (process.env.TAHAN_DI_PORT) return console.log(`Siap dicek: ${base}/pelanggan/order/${id}`);
  const list = await admin.req('/admin/invoice?status=Unpaid');
  assert.ok(list.html.includes('Pilihan: QRIS'));
  r = await siti.post(`/pelanggan/order/${id}/bayar`, { payment_method: 'Transfer Bank' }, '/pelanggan');
  assert.match(r.html, /8720 1234 56/, 'rekening BCA tampil');
  r = await andi.post(`/pelanggan/order/${id}/bayar/selesai`, {}, '/pelanggan');
  assert.match(andi.flash(r), /tidak ditemukan|sudah lunas|dulu/, 'orang lain tidak bisa melunasi');
  r = await siti.post(`/pelanggan/order/${id}/bayar/selesai`, {}, '/pelanggan');
  assert.match(siti.flash(r), /Invoice lunas/, 'tombol selesai: ' + siti.flash(r));
  r = await siti.post(`/pelanggan/order/${id}/bayar`, { payment_method: 'Tunai' }, '/pelanggan');
  assert.match(siti.flash(r), /sudah lunas/);

  // semua halaman tiap peran masih terbuka
  for (const url of ['/', '/login', '/daftar']) assert.strictEqual((await tamu.req(url)).status, 200, url);
  for (const url of ['/pelanggan', '/pelanggan/order', `/pelanggan/order/${id}`, '/pelanggan/order/10', '/pelanggan/order/9']) {
    assert.ok([200, 404].includes((await siti.req(url)).status), url);
  }
  for (const url of ['/admin', '/admin/teknisi', '/admin/invoice', '/admin/katalog']) assert.strictEqual((await admin.req(url)).status, 200, url);
  for (const url of ['/teknisi', `/teknisi/tugas/${id}`]) assert.strictEqual((await budi.req(url)).status, 200, url);

  server.close();
  console.log('SEMUA UJI LOLOS');
  process.exit(0);
})().catch((e) => { console.error('GAGAL:', e.message); process.exit(1); });
