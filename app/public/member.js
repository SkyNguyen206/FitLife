(() => {
  const form = document.getElementById('memberLookupForm');
  const input = document.getElementById('memberId');
  const status = document.getElementById('lookupStatus');
  const esc = value => String(value ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const money = value => `${new Intl.NumberFormat('vi-VN').format(Number(value || 0))} ₫`;
  const dateTime = value => {
    const raw = String(value ?? '');
    return raw.includes('T') ? raw.replace('T', ' ').slice(0, 16) : raw.slice(0, 16);
  };
  const empty = label => `<span class="card-state">${esc(label)}</span>`;
  const show = (id, html) => { document.getElementById(id).innerHTML = html; };

  form.addEventListener('submit', async event => {
    event.preventDefault();
    const maHV = Number(input.value);
    if (!Number.isInteger(maHV) || maHV < 1) {
      status.textContent = 'Mã hội viên cần là số nguyên dương.';
      input.focus();
      return;
    }
    const submit = form.querySelector('button');
    submit.disabled = true;
    status.textContent = 'Đang tải dữ liệu hội viên…';
    try {
      const response = await fetch('/api/member-portal/lookup', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        cache: 'no-store',
        body: JSON.stringify({ maHV }),
      });
      const data = await response.json();
      if (!response.ok || !data.ok) throw new Error(data.error || 'Không thể tải hồ sơ hội viên.');
      const member = data.member;
      document.getElementById('memberHeading').textContent = `Xin chào, ${member.HoTenHV}.`;
      document.getElementById('memberSubtitle').textContent = `Mã hội viên #${member.MaHV} · dữ liệu trả về trực tiếp từ FitLife Hub.`;

      const activePackages = (data.memberships || []).filter(item => Number(item.DangHoatDong) === 1);
      show('memberPackages', activePackages.length ? activePackages.map(item =>
        `<div class="data-row"><strong>${esc(item.TenGoi)}</strong><span>Đến ${esc(item.NgayHetHan)}</span></div>`
      ).join('') : empty('Không có gói đang hiệu lực'));

      show('memberBookings', data.bookings?.length ? data.bookings.slice(0, 5).map(item =>
        `<div class="data-row"><strong>${esc(dateTime(item.ThoiGianBatDau))}</strong><span>${esc(item.TenHLV || 'Chưa có HLV')} · ${esc(item.TrangThai)}</span></div>`
      ).join('') : empty('Chưa có lịch PT'));

      const rank = data.rank ? ` · Hạng ${esc(data.rank.TenHang)}` : '';
      const pointRows = (data.points || []).slice(0, 3).map(item =>
        `<div class="data-row"><strong>+${esc(item.SoDiem)} điểm</strong><span>${esc(item.NgayLap)} · ${esc(item.TrangThaiXet)}</span></div>`
      ).join('');
      show('memberPoints', `<p class="balance-line">${new Intl.NumberFormat('vi-VN').format(Number(member.DiemTichLuy || 0))} điểm${rank}</p>${pointRows || empty('Chưa có lịch sử cộng điểm')}`);

      show('memberInvoices', data.invoices?.length ? data.invoices.slice(0, 5).map(item =>
        `<div class="data-row"><strong>Hóa đơn #${esc(item.MaHD)} · ${money(item.SoTienThanhToan)}</strong><span>${esc(item.NgayLap)} · ${esc(item.TenCN)}</span></div>`
      ).join('') : empty('Chưa có hóa đơn'));

      show('memberProfile', `<div class="data-row"><strong>${esc(member.HoTenHV)}</strong><span>Mã hội viên #${esc(member.MaHV)}</span></div><div class="data-row"><strong>${esc(member.SDTHV)}</strong><span>${esc(member.Email || 'Chưa có email')}</span></div><div class="data-row"><strong>${esc(member.GioiTinh)}</strong><span>Đăng ký ${esc(member.NgayDangKy)}</span></div>`);
      status.textContent = 'Đã tải dữ liệu hội viên. Đây là chế độ demo theo MaHV, chưa có xác thực tài khoản.';
    } catch (error) {
      status.textContent = error.message || 'Có lỗi khi tải dữ liệu hội viên.';
      if (error.message?.includes('Không tìm thấy')) {
        document.getElementById('memberHeading').textContent = 'Chưa tìm thấy hội viên.';
        document.getElementById('memberSubtitle').textContent = 'Kiểm tra lại mã MaHV rồi thử lại.';
        show('memberPackages', empty('Không tìm thấy hội viên'));
        show('memberBookings', empty('Không tìm thấy hội viên'));
        show('memberPoints', empty('Không tìm thấy hội viên'));
        show('memberInvoices', empty('Không tìm thấy hội viên'));
        show('memberProfile', empty('Không tìm thấy hội viên'));
      }
    } finally {
      submit.disabled = false;
    }
  });
})();
