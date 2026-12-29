import { api, showMsg, showErr, setBusy, renderTable, formDataObj } from './common.js';

/**
 * M3 (Tony - Check-in & Lịch PT)
 * DM-05 (KB-05, KT-01 phần check-in): POST /api/m3/check-in-out
 * DM-06 (KB-06, KT-05): POST /api/m3/dat-lich-pt
 * DM-07 (KB-07, KT-05): POST /api/m3/huy-doi-lich-pt
 * DM-08 (KB-07, KT-05): POST /api/m3/hoan-thanh-danh-gia-pt
 */
export function initModule3() {
  const loadedLists = new Set();
  async function loadRecentCheckIns(el, maHV) {
    try {
      const qs = maHV ? `?maHV=${encodeURIComponent(maHV)}` : '';
      const data = await api(`/api/m3/check-in-recent${qs}`);
      if (el.querySelector('.msg.info')?.textContent.startsWith('Đang tải')) el.innerHTML = '';
      if (data.rows?.length) showMsg(el, `Đã tải ${data.rows.length} lượt check-in gần đây.`, 'info');
      const wrap = document.createElement('div');
      renderTable(wrap, data.rows, {
        labels: {
          MaCheckIn: 'Mã CI',
          MaHV: 'Mã HV',
          HoTenHV: 'Hội viên',
          MaCN: 'Mã CN',
          TenCN: 'Chi nhánh',
          MaThietBi: 'Mã TB',
          TenThietBi: 'Thiết bị',
          ThoiGianVao: 'Giờ vào',
          ThoiGianRa: 'Giờ ra',
        },
        empty: 'Chưa có lượt check-in nào.',
      });
      el.appendChild(wrap);
    } catch (err) {
      showErr(el, err);
    }
  }

  async function loadLichHenPt(el) {
    try {
      const data = await api('/api/m3/lich-hen-pt');
      if (el.querySelector('.msg.info')?.textContent.startsWith('Đang tải')) el.innerHTML = '';
      if (data.rows?.length) showMsg(el, `Đã tải ${data.rows.length} lịch hẹn PT gần đây.`, 'info');
      const wrap = document.createElement('div');
      renderTable(wrap, data.rows, {
        labels: {
          MaLichHen: 'Mã LH',
          MaGoiDM: 'Mã gói ĐM',
          HoTenHV: 'Hội viên',
          TenHLV: 'HLV',
          TenCN: 'Chi nhánh',
          ThoiGianBatDau: 'Bắt đầu',
          ThoiGianKetThuc: 'Kết thúc',
          TrangThai: 'Trạng thái',
          DiemDanhGia: 'Điểm',
          NhanXet: 'Nhận xét',
        },
        empty: 'Chưa có lịch hẹn PT nào.',
      });
      el.appendChild(wrap);
    } catch (err) {
      showErr(el, err);
    }
  }

  // DM-05: Check-in / Check-out
  const dm05Form = document.getElementById('m3Dm05Form');
  const dm05Result = document.getElementById('m3Dm05Result');
  dm05Form?.addEventListener('submit', async (e) => {
    e.preventDefault();
    const btn = dm05Form.querySelector('button[type="submit"]');
    setBusy(btn, true, 'Đang xử lý...');
    try {
      const payload = formDataObj(dm05Form);
      const data = await api('/api/m3/check-in-out', {
        method: 'POST',
        body: JSON.stringify(payload),
      });
      showMsg(dm05Result, data.message, 'ok');
      await loadRecentCheckIns(dm05Result, payload.maHV);
    } catch (err) {
      showErr(dm05Result, err);
    } finally {
      setBusy(btn, false);
    }
  });

  document.getElementById('btnM3LoadCheckIn')?.addEventListener('click', async () => {
    dm05Result.innerHTML = '';
    await loadRecentCheckIns(dm05Result);
  });

  // DM-06: Đặt lịch PT
  const dm06Form = document.getElementById('m3Dm06Form');
  const dm06Result = document.getElementById('m3Dm06Result');
  dm06Form?.addEventListener('submit', async (e) => {
    e.preventDefault();
    const btn = dm06Form.querySelector('button[type="submit"]');
    setBusy(btn, true, 'Đang đặt lịch...');
    try {
      const payload = formDataObj(dm06Form);
      const data = await api('/api/m3/dat-lich-pt', {
        method: 'POST',
        body: JSON.stringify(payload),
      });
      showMsg(dm06Result, data.message, 'ok');
      await loadLichHenPt(dm06Result);
    } catch (err) {
      showErr(dm06Result, err);
    } finally {
      setBusy(btn, false);
    }
  });

  document.getElementById('btnM3LoadLichPt')?.addEventListener('click', async () => {
    dm06Result.innerHTML = '';
    await loadLichHenPt(dm06Result);
  });

  // The list portions of these tabs are read-only, so load them on first entry.
  // Mutating operations still wait for an explicit form submission.
  window.addEventListener('fitlife:home', async (event) => {
    const tab = event.detail?.tab;
    if (tab === 'm3-checkin-out' && !loadedLists.has(tab) && dm05Result) {
      loadedLists.add(tab);
      showMsg(dm05Result, 'Đang tải các lượt check-in gần đây…');
      await loadRecentCheckIns(dm05Result);
    }
    if (tab === 'm3-dat-lich-pt' && !loadedLists.has(tab) && dm06Result) {
      loadedLists.add(tab);
      showMsg(dm06Result, 'Đang tải lịch hẹn PT…');
      await loadLichHenPt(dm06Result);
    }
    if (tab === 'm3-huy-doi-lich' && !loadedLists.has(tab) && dm07Result) {
      loadedLists.add(tab);
      showMsg(dm07Result, 'Đang tải lịch để chọn mã hẹn…');
      await loadLichHenPt(dm07Result);
    }
    if (tab === 'm3-hoan-thanh-danh-gia' && !loadedLists.has(tab) && dm08Result) {
      loadedLists.add(tab);
      showMsg(dm08Result, 'Đang tải lịch để chọn mã hẹn…');
      await loadLichHenPt(dm08Result);
    }
  });

  window.addEventListener('fitlife:refresh', async () => {
    if (document.getElementById('view-home')?.classList.contains('hidden')) return;
    const tab = document.querySelector('[data-tab-panel]:not(.hidden)')?.dataset.tabPanel;
    if (tab === 'm3-checkin-out' && dm05Result) {
      dm05Result.innerHTML = '';
      showMsg(dm05Result, 'Đang tải các lượt check-in gần đây…');
      await loadRecentCheckIns(dm05Result);
    } else if (['m3-dat-lich-pt', 'm3-huy-doi-lich', 'm3-hoan-thanh-danh-gia'].includes(tab)) {
      const target = {
        'm3-dat-lich-pt': dm06Result,
        'm3-huy-doi-lich': dm07Result,
        'm3-hoan-thanh-danh-gia': dm08Result,
      }[tab];
      if (!target) return;
      target.innerHTML = '';
      showMsg(target, 'Đang tải lịch hẹn PT…');
      await loadLichHenPt(target);
    }
  });

  // DM-07: Đổi / Hủy lịch PT
  const dm07Form = document.getElementById('m3Dm07Form');
  const dm07Result = document.getElementById('m3Dm07Result');
  dm07Form?.addEventListener('submit', async (e) => {
    e.preventDefault();
    const btn = dm07Form.querySelector('button[type="submit"]');
    setBusy(btn, true, 'Đang cập nhật...');
    try {
      const payload = formDataObj(dm07Form);
      const data = await api('/api/m3/huy-doi-lich-pt', {
        method: 'POST',
        body: JSON.stringify(payload),
      });
      showMsg(dm07Result, data.message, 'ok');
      await loadLichHenPt(dm07Result);
    } catch (err) {
      showErr(dm07Result, err);
    } finally {
      setBusy(btn, false);
    }
  });

  // DM-08: Hoàn thành & Đánh giá PT
  const dm08Form = document.getElementById('m3Dm08Form');
  const dm08Result = document.getElementById('m3Dm08Result');
  dm08Form?.addEventListener('submit', async (e) => {
    e.preventDefault();
    const btn = dm08Form.querySelector('button[type="submit"]');
    setBusy(btn, true, 'Đang lưu...');
    try {
      const payload = formDataObj(dm08Form);
      const data = await api('/api/m3/hoan-thanh-danh-gia-pt', {
        method: 'POST',
        body: JSON.stringify(payload),
      });
      showMsg(dm08Result, data.message, 'ok');
      await loadLichHenPt(dm08Result);
    } catch (err) {
      showErr(dm08Result, err);
    } finally {
      setBusy(btn, false);
    }
  });
}
