const fs = require('fs');
const path = require('path');

// ---------- Format ----------
const rupiahFmt = new Intl.NumberFormat('id-ID', { style: 'currency', currency: 'IDR', maximumFractionDigits: 0 });
const rupiah = (n) => rupiahFmt.format(Number(n || 0));

const dateFmt = new Intl.DateTimeFormat('id-ID', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'Asia/Jakarta' });
const dateTimeFmt = new Intl.DateTimeFormat('id-ID', {
  day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit', timeZone: 'Asia/Jakarta',
});
const tanggal = (d) => (d ? dateFmt.format(new Date(d)) : '—');
const waktu = (d) => (d ? dateTimeFmt.format(new Date(d)) : '—');

const kode = (prefix, id) => `${prefix}-${String(id).padStart(5, '0')}`;

// ---------- Status ----------
const STATUS = {
  Pending:       { label: 'Menunggu', tone: 'neutral', icon: 'clock' },
  Assigned:      { label: 'Ditugaskan', tone: 'info', icon: 'user-check' },
  Diagnosed:     { label: 'Didiagnosa', tone: 'warn', icon: 'clipboard-list' },
  'In Progress': { label: 'Sedang dikerjakan', tone: 'primary', icon: 'wrench' },
  Completed:     { label: 'Selesai', tone: 'success', icon: 'circle-check' },
  Cancelled:     { label: 'Dibatalkan', tone: 'danger', icon: 'circle-x' },
};
const FLOW = ['Pending', 'Assigned', 'Diagnosed', 'In Progress', 'Completed'];

const APPROVAL = {
  Waiting:  { label: 'Menunggu jawaban', tone: 'warn' },
  Approved: { label: 'Disetujui', tone: 'success' },
  Rejected: { label: 'Ditolak', tone: 'danger' },
};
const PAYMENT = {
  Unpaid: { label: 'Belum lunas', tone: 'warn' },
  Paid:   { label: 'Lunas', tone: 'success' },
};
const WARRANTY = {
  Active:  { label: 'Garansi aktif', tone: 'success' },
  Claimed: { label: 'Sudah diklaim', tone: 'info' },
  Expired: { label: 'Kedaluwarsa', tone: 'neutral' },
};

// ---------- Ikon (Lucide, SVG inline dari server) ----------
// Path langsung (bukan require.resolve) agar cocok dengan bundle Vercel yang hanya
// menyertakan node_modules/lucide-static/icons/** (lihat vercel.json → includeFiles).
const ICON_DIR = path.join(__dirname, '..', 'node_modules', 'lucide-static', 'icons');
const iconCache = new Map();
function icon(name, cls = '') {
  const key = name + '|' + cls;
  if (iconCache.has(key)) return iconCache.get(key);
  let svg;
  try {
    svg = fs.readFileSync(path.join(ICON_DIR, `${name}.svg`), 'utf8');
  } catch {
    svg = '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"></svg>';
  }
  svg = svg
    .replace(/<!--[\s\S]*?-->/g, '')
    .replace(/\s(width|height)="24"/g, '')
    .replace('<svg', `<svg aria-hidden="true" focusable="false" class="icon ${cls}"`)
    .replace(/class="lucide[^"]*"/, '')
    .trim();
  iconCache.set(key, svg);
  return svg;
}

const CATEGORY_ICON = {
  AC: 'air-vent',
  Kulkas: 'refrigerator',
  'Mesin Cuci': 'washing-machine',
  TV: 'tv',
  Dispenser: 'glass-water',
  Microwave: 'microwave',
};
const categoryIcon = (name) => CATEGORY_ICON[name] || 'plug';

const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const badge = (map, key) => {
  const m = map[key] || { label: key, tone: 'neutral' };
  return `<span class="badge tone-${m.tone}">${esc(m.label)}</span>`;
};
const initials = (name) => String(name || '?').split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0].toUpperCase()).join('');
const daysLeft = (d) => Math.ceil((new Date(d).setHours(23, 59, 59) - Date.now()) / 86400000);

module.exports = {
  rupiah, tanggal, waktu, kode, STATUS, FLOW, APPROVAL, PAYMENT, WARRANTY, icon, categoryIcon,
  esc, badge, initials, daysLeft,
};
