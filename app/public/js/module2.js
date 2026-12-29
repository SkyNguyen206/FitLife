import { api, showMsg, showErr, setBusy, renderTable, formDataObj } from './common.js';

/**
 * M2 (Thiên - Hội viên & Loyalty)
 * DM-04 (KB-04, KT-01 phần cổng): Kiểm tra quyền vào cổng -> GET /api/m2/kiem-tra-quyen-vao-cong
 * Tra cứu lịch sử thay đổi hạng -> GET /api/m2/lich-su-hang
 * Tra cứu lịch sử cộng điểm    -> GET /api/m2/lich-su-diem
 * Đăng ký/mua gói và ghi điểm/xét hạng nằm trong luồng hóa đơn (M4) và job 00:10.
 */
export function initModule2() {
  function renderKV(el, pairs) {
    const rows = pairs.map(([label, value, isCode]) => ({
      ThongTin: label,
      GiaTri:
        value === null || value === undefined || value === ''
          ? '—'
          : isCode
            ? String(value)
            : value,
    }));
    const wrap = document.createElement('div');
    renderTable(wrap, rows, {
      columns: ['ThongTin', 'GiaTri'],
      labels: { ThongTin: 'Thông tin', GiaTri: 'Giá trị' },
    });
    el.appendChild(wrap);
  }

  function appendHeading(el, text) {
    const p = document.createElement('p');
    p.className = 'muted';
    p.textContent = text;
    el.appendChild(p);
  }

  function buildHistoryQuery(payload) {
    const qs = new URLSearchParams();
    qs.set('maHV', payload.maHV);
    if (payload.tuNgay) qs.set('tuNgay', payload.tuNgay);
    if (payload.denNgay) qs.set('denNgay', payload.denNgay);
    if (payload.thuTu) qs.set('thuTu', payload.thuTu);
    return qs.toString();
  }

  function wireHistory(formId, resultId, endpoint, labels) {
    const form = document.getElementById(formId);
    const el = document.getElementById(resultId);
    form?.addEventListener('submit', async (e) => {
      e.preventDefault();
      const btn = form.querySelector('button[type="submit"]');
      setBusy(btn, true, 'Đang tải...');
      showMsg(el, 'Đang tải lịch sử...');
      try {
        const data = await api(`${endpoint}?${buildHistoryQuery(formDataObj(form))}`);
        el.innerHTML = '';
        showMsg(
          el,
          data.hoTenHV
            ? `Hội viên #${data.maHV} - ${data.hoTenHV} · Tổng ${data.tongSoDong} dòng`
            : `Không tìm thấy hội viên #${data.maHV}.`,
          data.hoTenHV ? 'ok' : 'err',
        );
        if (data.message) {
          const note = document.createElement('p');
          note.className = 'muted';
          note.textContent = data.message;
          el.appendChild(note);
        }
        if (data.rows?.length) {
          const wrap = document.createElement('div');
          renderTable(wrap, data.rows, { labels });
          el.appendChild(wrap);
        }
      } catch (err) {
        showErr(el, err);
      } finally {
        setBusy(btn, false);
      }
    });
  }

  wireHistory('m2LichSuHangForm', 'm2LichSuHangResult', '/api/m2/lich-su-hang', {
    ThoiDiemHieuLuc: 'Thời điểm hiệu lực',
    MaHang: 'Mã hạng',
    TenHang: 'Hạng',
    DiemToiThieu: 'Ngưỡng điểm',
    TyLeGiamGia: 'Tỷ lệ giảm giá',
  });

  wireHistory('m2LichSuDiemForm', 'm2LichSuDiemResult', '/api/m2/lich-su-diem', {
    MaHD: 'Mã hóa đơn',
    NgayLap: 'Ngày lập',
    ThoiDiem: 'Thời điểm ghi điểm',
    SoDiem: 'Số điểm',
    TrangThaiXet: 'Trạng thái xét',
  });

  // ------------------------------------------------------------------
  // DM-04: Kiểm tra quyền vào cổng (dùng fn_CoGoiHieuLuc)
  // ------------------------------------------------------------------
  const dm04Form = document.getElementById('m2Dm04Form');
  const dm04Result = document.getElementById('m2Dm04Result');

  dm04Form?.addEventListener('submit', async (e) => {
    e.preventDefault();
    const btn = dm04Form.querySelector('button[type="submit"]');
    setBusy(btn, true, 'Đang kiểm tra...');
    try {
      const payload = formDataObj(dm04Form);
      const qs = new URLSearchParams();
      qs.set('maHV', payload.maHV);
      if (payload.ngay) qs.set('ngay', payload.ngay);
      const data = await api(`/api/m2/kiem-tra-quyen-vao-cong?${qs.toString()}`);
      showMsg(dm04Result, data.message, data.duocVao ? 'ok' : 'err');
      renderKV(dm04Result, [
        ['Hội viên', data.hoTenHV ? `#${data.maHV} - ${data.hoTenHV}` : `#${data.maHV} (không tìm thấy)`],
        ['Ngày kiểm tra', data.ngay],
        ['Quyền vào cổng', data.duocVao ? 'ĐƯỢC VÀO (MỞ cổng)' : 'KHÔNG ĐƯỢC VÀO (ĐÓNG cổng)'],
        ['Giá trị fn_CoGoiHieuLuc', data.coGoiHieuLuc],
        ['Số gói còn hiệu lực', data.goiConHieuLuc?.length ?? 0],
      ]);
      if (data.goiConHieuLuc?.length) {
        appendHeading(dm04Result, 'Các gói còn hiệu lực');
        const wrap = document.createElement('div');
        renderTable(wrap, data.goiConHieuLuc, {
          labels: {
            MaGoiDM: 'Mã gói ĐM',
            TenGoi: 'Gói dịch vụ',
            NgayBatDau: 'Bắt đầu',
            NgayHetHan: 'Hết hạn',
            TrangThai: 'Trạng thái',
          },
        });
        dm04Result.appendChild(wrap);
      }
    } catch (err) {
      showErr(dm04Result, err);
    } finally {
      setBusy(btn, false);
    }
  });

  function dienVaKiemTra(maHV) {
    const input = document.getElementById('m2Dm04MaHV');
    if (!input) return;
    input.value = String(maHV);
    if (dm04Form && typeof dm04Form.requestSubmit === 'function') {
      dm04Form.requestSubmit();
    }
  }
  document.getElementById('btnM2Dm04PresetCoGoi')?.addEventListener('click', () => dienVaKiemTra(1));
  document.getElementById('btnM2Dm04PresetHetGoi')?.addEventListener('click', () => dienVaKiemTra(8));

  window.addEventListener('fitlife:refresh', () => {
    if (document.getElementById('view-home')?.classList.contains('hidden')) return;
    const activeKey = document.querySelector('[data-tab-panel]:not(.hidden)')?.dataset.tabPanel;
    const formByTab = {
      'm2-lich-su-hang': 'm2LichSuHangForm',
      'm2-lich-su-diem': 'm2LichSuDiemForm',
      'm2-kiem-tra-cong': 'm2Dm04Form',
    };
    const formId = formByTab[activeKey];
    const form = formId ? document.getElementById(formId) : null;
    if (form && form.elements.maHV?.value) form.requestSubmit();
  });
}
