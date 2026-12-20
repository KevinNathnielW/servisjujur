// Interaksi kecil (progressive enhancement — semua form tetap jalan tanpa JS)
(function () {
  // Menu samping di layar kecil
  const toggle = document.getElementById('navToggle');
  const shell = document.getElementById('shell');
  if (toggle && shell) {
    const set = (open) => {
      shell.classList.toggle('nav-open', open);
      toggle.setAttribute('aria-expanded', String(open));
    };
    toggle.addEventListener('click', () => set(!shell.classList.contains('nav-open')));
    document.addEventListener('keydown', (e) => { if (e.key === 'Escape') set(false); });
    shell.addEventListener('click', (e) => {
      if (shell.classList.contains('nav-open') && !e.target.closest('.sidebar') && !e.target.closest('#navToggle')) set(false);
    });
  }

  // Navbar publik: garis bawah saat scroll
  const pub = document.querySelector('.pub-nav');
  if (pub) {
    const on = () => pub.classList.toggle('scrolled', window.scrollY > 8);
    on();
    window.addEventListener('scroll', on, { passive: true });
  }

  // Konfirmasi untuk aksi penting
  document.querySelectorAll('form[data-confirm]').forEach((f) => {
    f.addEventListener('submit', (e) => {
      if (!window.confirm(f.dataset.confirm)) e.preventDefault();
    });
  });

  // Cegah kirim ganda + tampilkan status memproses
  document.querySelectorAll('form').forEach((f) => {
    f.addEventListener('submit', (e) => {
      if (e.defaultPrevented) return;
      const btn = e.submitter || f.querySelector('button[type="submit"]');
      if (f.dataset.busy) { e.preventDefault(); return; }
      f.dataset.busy = '1';
      if (btn) {
        btn.setAttribute('aria-busy', 'true');
        btn.style.opacity = '.7';
      }
    });
  });
  // Kembali lewat tombol Back (bfcache): aktifkan lagi form
  window.addEventListener('pageshow', () => {
    document.querySelectorAll('form[data-busy]').forEach((f) => {
      delete f.dataset.busy;
      f.querySelectorAll('[aria-busy]').forEach((b) => { b.removeAttribute('aria-busy'); b.style.opacity = ''; });
    });
  });

  // Format angka rupiah saat diketik
  document.querySelectorAll('input[data-rupiah]').forEach((inp) => {
    const fmt = () => {
      const digits = inp.value.replace(/\D/g, '');
      inp.value = digits ? Number(digits).toLocaleString('id-ID') : '';
    };
    inp.addEventListener('input', fmt);
    fmt();
  });

  // Pratinjau & validasi foto bukti
  document.querySelectorAll('input[type="file"][data-preview]').forEach((inp) => {
    const img = document.getElementById(inp.dataset.preview);
    const name = document.getElementById(inp.dataset.preview + '-name');
    inp.addEventListener('change', () => {
      const f = inp.files && inp.files[0];
      if (!f) return;
      if (!['image/jpeg', 'image/png'].includes(f.type) || f.size > 2 * 1024 * 1024) {
        alert('Foto harus JPG/PNG dan maksimal 2 MB.');
        inp.value = '';
        return;
      }
      if (name) name.textContent = f.name + ' · ' + Math.round(f.size / 1024) + ' KB';
      if (img) { img.src = URL.createObjectURL(f); img.hidden = false; }
    });
  });

  // Mode order: tampilkan pilihan invoice garansi hanya saat klaim
  const modeInputs = document.querySelectorAll('input[name="mode"]');
  const claimBox = document.getElementById('claimBox');
  if (modeInputs.length && claimBox) {
    const sync = () => {
      const claim = document.querySelector('input[name="mode"]:checked')?.value === 'claim';
      claimBox.hidden = !claim;
    };
    modeInputs.forEach((m) => m.addEventListener('change', sync));
    sync();
    // Pilih invoice → unit ikut terpilih
    claimBox.querySelectorAll('input[name="warranty_invoice_id"]').forEach((r) => {
      r.addEventListener('change', () => {
        const u = document.getElementById('appliance_id');
        if (u && r.dataset.appliance) u.value = r.dataset.appliance;
      });
    });
  }

  // Kalender: matikan jam yang penuh untuk teknisi terpilih
  document.querySelectorAll('.calendar').forEach((cal) => {
    const busy = JSON.parse(cal.dataset.busy);
    const sync = () => {
      const tech = cal.dataset.tech || cal.querySelector('input[name="technician_id"]:checked')?.value;
      cal.querySelectorAll('input[name="slot"]').forEach((s) => {
        s.disabled = tech ? busy[tech].includes(s.value) : Object.values(busy).every((list) => list.includes(s.value));
        if (s.disabled) s.checked = false;
      });
    };
    cal.querySelectorAll('input[name="technician_id"]').forEach((r) => r.addEventListener('change', sync));
    sync();
  });

  // Isi cepat akun demo di halaman login
  document.querySelectorAll('[data-demo]').forEach((b) => {
    b.addEventListener('click', () => {
      const [role, email] = b.dataset.demo.split('|');
      const r = document.querySelector(`input[name="role"][value="${role}"]`);
      if (r) r.checked = true;
      document.getElementById('email').value = email;
      document.getElementById('password').value = 'demo1234';
      document.getElementById('password').focus();
    });
  });
})();
