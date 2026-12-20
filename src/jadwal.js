// Slot kunjungan: 5 per teknisi per hari (aturan yang sama dijaga trigger fn_services_jadwal).
const db = require('./db');

const SLOTS = ['08:00', '10:00', '13:00', '15:00', '17:00'];
const DAYS = 14;

const wibDate = (d) => new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Jakarta' }).format(d);
const slotKey = (d) => `${wibDate(new Date(d))} ${new Intl.DateTimeFormat('en-GB', { timeZone: 'Asia/Jakarta', hour: '2-digit', minute: '2-digit' }).format(new Date(d))}`;
// "2026-12-08 08:00" (WIB) -> nilai untuk kolom TIMESTAMPTZ, null bila format salah
const toTimestamp = (key) => (/^\d{4}-\d{2}-\d{2} (08|10|13|15|17):00$/.test(key || '') ? `${key}:00+07:00` : null);

// 14 hari ke depan mulai besok
function days() {
  return Array.from({ length: DAYS }, (_, i) => {
    const d = new Date(Date.now() + (i + 1) * 86400000);
    return {
      date: wibDate(d),
      label: new Intl.DateTimeFormat('id-ID', { weekday: 'short', day: 'numeric', month: 'short', timeZone: 'Asia/Jakarta' }).format(d),
    };
  });
}

// Daftar teknisi + slot yang sudah terisi: { [technician_id]: ['2026-12-08 08:00', ...] }
// excludeServiceId: saat reschedule, jadwal order itu sendiri tidak dihitung penuh
async function availability(excludeServiceId = 0) {
  const [techs, rows] = await Promise.all([
    db.many('SELECT technician_id, full_name, specialization FROM technicians ORDER BY full_name'),
    db.many(`SELECT technician_id, visit_check_at, visit_repair_at FROM services
              WHERE status NOT IN ('Completed','Cancelled') AND technician_id IS NOT NULL AND service_id <> $1`, [excludeServiceId]),
  ]);
  const busy = Object.fromEntries(techs.map((t) => [t.technician_id, []]));
  for (const r of rows) {
    for (const v of [r.visit_check_at, r.visit_repair_at]) if (v) busy[r.technician_id].push(slotKey(v));
  }
  return { techs, busy, days: days(), slots: SLOTS };
}

// "Bebas": teknisi yang kosong di slot itu dan paling sedikit kunjungannya hari itu
async function pickTechnician(key) {
  const { techs, busy } = await availability();
  const load = (id) => busy[id].filter((k) => k.startsWith(key.slice(0, 10))).length;
  const free = techs.filter((t) => !busy[t.technician_id].includes(key)).sort((a, b) => load(a.technician_id) - load(b.technician_id));
  return free.length ? free[0].technician_id : null;
}

module.exports = { SLOTS, availability, pickTechnician, toTimestamp, slotKey };
