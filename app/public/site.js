(() => {
  const nav = document.querySelector('.site-nav');
  const toggle = document.querySelector('.menu-toggle');
  toggle?.addEventListener('click', () => {
    const open = toggle.getAttribute('aria-expanded') !== 'true';
    toggle.setAttribute('aria-expanded', String(open));
    nav?.classList.toggle('open', open);
    toggle.querySelector('span').textContent = open ? '−' : '＋';
  });
  nav?.querySelectorAll('a').forEach(link => link.addEventListener('click', () => {
    nav.classList.remove('open'); toggle?.setAttribute('aria-expanded', 'false');
    if (toggle) toggle.querySelector('span').textContent = '＋';
  }));
  const money = value => new Intl.NumberFormat('vi-VN').format(Number(value || 0)) + ' ₫';
  const safeText = value => String(value ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const clockTime = value => {
    const raw = String(value ?? '');
    const match = raw.match(/(?:T|^)(\d{2}:\d{2})/);
    return match ? match[1] : raw.slice(0, 5);
  };
  const packageTarget = document.getElementById('package-list');
  const branchTarget = document.getElementById('branch-list');
  fetch('/api/m4/public-catalog').then(response => {
    if (!response.ok) throw new Error('Không thể tải danh mục.');
    return response.json();
  }).then(data => {
    if (!data.ok) throw new Error('Danh mục chưa sẵn sàng.');
    const packages = data.goiDichVu || [];
    packageTarget.innerHTML = packages.length ? packages.map((item, index) => {
      const duration = Number(item.ThoiHan);
      const extra = item.LoaiGoi === 'PT 1-1' && item.SoBuoiPT ? ` · ${item.SoBuoiPT} buổi PT` : '';
      return `<article class="package-card"><div class="package-top"><span>${String(index + 1).padStart(2, '0')} / ${safeText(item.LoaiGoi).toUpperCase()}</span><span>↗</span></div><div><h3>${safeText(item.TenGoi)}</h3><p class="package-meta">${duration} tháng${extra}</p><p class="package-price">${money(item.GiaBan)} <small>/ gói</small></p></div></article>`;
    }).join('') : '<div class="empty-card">Danh mục gói tập hiện chưa có dữ liệu.</div>';
    const branches = data.chiNhanh || [];
    branchTarget.innerHTML = branches.length ? branches.map((item, index) => {
      const hours = `${clockTime(item.GioMo)} – ${clockTime(item.GioDong)}`;
      return `<article class="branch-card"><span class="branch-number">BRANCH ${String(index + 1).padStart(2, '0')}</span><h3>${safeText(item.TenCN)}</h3><p>${safeText(item.DiaChi)}</p><p>${safeText(item.SDT)}</p><p class="branch-hours">Mỗi ngày · ${safeText(hours)}</p></article>`;
    }).join('') : '<div class="empty-card">Thông tin chi nhánh hiện chưa có dữ liệu.</div>';
  }).catch(() => {
    packageTarget.innerHTML = '<div class="empty-card">Chưa tải được danh mục gói tập. Vui lòng thử lại sau.</div>';
    branchTarget.innerHTML = '<div class="empty-card">Chưa tải được danh sách chi nhánh. Vui lòng thử lại sau.</div>';
  });
})();
