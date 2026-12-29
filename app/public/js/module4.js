import { api, esc, showMsg, showErr, setBusy, renderTable, formDataObj } from './common.js';

/**
 * M4 (Thảo - Hóa đơn & Báo cáo)
 * DM-02 (KB-02, KT-03): Lập hóa đơn bán lẻ/mua gói (Thêm)             -> POST /api/m4/lap-hoa-don
 * DM-14 (KB-10, KT-03): Báo cáo doanh thu theo chi nhánh/kỳ (Thống kê) -> GET  /api/m4/bao-cao-doanh-thu
 * DM-15 (KB-10, KT-03): Báo cáo tỷ lệ lấp đầy theo khung giờ (Thống kê) -> GET  /api/m4/bao-cao-ty-le-lap-day
 *
 * Đối tượng CSDL:
 *  - dbo.usp_ThanhToan_HoaDon + dbo.tvp_DongHoaDon
 *  - dbo.usp_BaoCao_DoanhThu
 *  - dbo.usp_BaoCao_TyLeLapDay (+ dbo.fn_LapDayTheoGio)
 *  - dbo.usp_DoiSoat_DoanhThu (minh chứng KT-03)
 */
export function initModule4() {
  const loadedReports = new Set();
  let meta = { chiNhanh: [], nhanVien: [], sanPham: [], goiDichVu: [] };

  function formatVND(value) {
    const n = Number(value);
    if (!Number.isFinite(n)) return '—';
    return `${n.toLocaleString('vi-VN')} đ`;
  }

  function formatNumber(value) {
    const n = Number(value);
    if (!Number.isFinite(n)) return '—';
    return n.toLocaleString('vi-VN');
  }

  function formatHour(hour) {
    const h = Number(hour);
    if (!Number.isFinite(h)) return '—';
    const start = String(h).padStart(2, '0');
    const end = String((h + 1) % 24).padStart(2, '0');
    return `${start}:00–${end}:00`;
  }

  function fillSelect(select, items, valueKey, labelFn, placeholder) {
    if (!select) return;
    const oldValue = select.value;
    select.innerHTML = '';
    if (placeholder !== undefined) {
      const opt = document.createElement('option');
      opt.value = '';
      opt.textContent = placeholder;
      select.appendChild(opt);
    }
    for (const item of items) {
      const opt = document.createElement('option');
      opt.value = String(item[valueKey]);
      opt.textContent = labelFn(item);
      select.appendChild(opt);
    }
    if (oldValue && [...select.options].some((o) => o.value === oldValue)) {
      select.value = oldValue;
    }
  }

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
    p.className = 'subhead';
    p.textContent = text;
    el.appendChild(p);
  }

  // ==================================================================
  // DM-02: Lập hóa đơn
  // ==================================================================
  const dm02Form = document.getElementById('m4Dm02Form');
  const dm02Result = document.getElementById('m4Dm02Result');
  const dm02MaCN = document.getElementById('m4Dm02MaCN');
  const dm02MaNVLap = document.getElementById('m4Dm02MaNVLap');
  const dm02MaHV = document.getElementById('m4Dm02MaHV');
  const dm02KhachMoi = document.getElementById('m4Dm02KhachMoi');
  const dm02Dong = document.getElementById('m4Dm02Dong');
  const dm02TamTinh = document.getElementById('m4Dm02TamTinh');

  const dm14Form = document.getElementById('m4Dm14Form');
  const dm14Result = document.getElementById('m4Dm14Result');
  const dm14DoiSoat = document.getElementById('m4Dm14DoiSoat');
  const dm14MaCN = document.getElementById('m4Dm14MaCN');

  const dm15Form = document.getElementById('m4Dm15Form');
  const dm15Result = document.getElementById('m4Dm15Result');
  const dm15MaCN = document.getElementById('m4Dm15MaCN');

  function renderNhanVien() {
    if (!dm02MaCN || !dm02MaNVLap) return;
    const maCN = Number(dm02MaCN.value);
    const rows = (meta.nhanVien || []).filter((nv) => Number(nv.MaCN) === maCN);
    fillSelect(dm02MaNVLap, rows, 'MaNV', (nv) => `${nv.MaNV} - ${nv.HoTen} (${nv.ChucVu})`);
  }

  function timMatHang(loai, maHang) {
    const list = loai === 'GOI' ? meta.goiDichVu : meta.sanPham;
    const key = loai === 'GOI' ? 'MaGoi' : 'MaSP';
    return (list || []).find((item) => Number(item[key]) === Number(maHang)) || null;
  }

  function buildItemOptions(loai, selected) {
    const list = loai === 'GOI' ? meta.goiDichVu : meta.sanPham;
    const key = loai === 'GOI' ? 'MaGoi' : 'MaSP';
    return (list || [])
      .map((item) => {
        const ma = item[key];
        const label =
          loai === 'GOI'
            ? `${item.MaGoi} - ${item.TenGoi} (${item.ThoiHan} tháng, ${formatVND(item.GiaBan)})`
            : `${item.MaSP} - ${item.TenSP} (${formatVND(item.GiaBan)}, tồn ${item.SoLuongTon})`;
        const isSelected = Number(ma) === Number(selected) ? ' selected' : '';
        return `<option value="${esc(ma)}"${isSelected}>${esc(label)}</option>`;
      })
      .join('');
  }

  function updateLine(div) {
    const loaiSel = div.querySelector('.m4-line-loai');
    const hangSel = div.querySelector('.m4-line-hang');
    const qtyInput = div.querySelector('.m4-line-soluong');
    const metaEl = div.querySelector('.line-meta');
    if (!loaiSel || !hangSel || !qtyInput || !metaEl) return;

    const loai = loaiSel.value;
    const item = timMatHang(loai, hangSel.value);
    if (!item) {
      metaEl.textContent = 'Chưa có dữ liệu mặt hàng.';
      return;
    }
    if (loai === 'GOI') {
      metaEl.textContent = `Đơn giá: ${formatVND(item.GiaBan)} · Gói ${item.ThoiHan} tháng`;
    } else {
      metaEl.textContent = `Đơn giá: ${formatVND(item.GiaBan)} · Tồn: ${formatNumber(item.SoLuongTon)}`;
    }
  }

  function updateTamTinh() {
    if (!dm02Dong || !dm02TamTinh) return;
    let total = 0;
    let soDong = 0;
    for (const div of dm02Dong.children) {
      const loaiSel = div.querySelector('.m4-line-loai');
      const hangSel = div.querySelector('.m4-line-hang');
      const qtyInput = div.querySelector('.m4-line-soluong');
      if (!loaiSel || !hangSel || !qtyInput) continue;
      const item = timMatHang(loaiSel.value, hangSel.value);
      if (!item) continue;
      const qty = Number(qtyInput.value) || 0;
      total += Number(item.GiaBan) * qty;
      soDong += 1;
    }
    dm02TamTinh.textContent = soDong ? `Tạm tính: ${formatVND(total)} (${soDong} dòng)` : '';
  }

  function updateRemoveButtons() {
    if (!dm02Dong) return;
    const onlyOne = dm02Dong.children.length <= 1;
    dm02Dong.querySelectorAll('.m4-line-xoa').forEach((btn) => {
      btn.disabled = onlyOne;
    });
  }

  function updateKhachMoi() {
    if (!dm02KhachMoi || !dm02Dong || !dm02MaHV) return;
    const coGoi = [...dm02Dong.children].some(
      (div) => div.querySelector('.m4-line-loai')?.value === 'GOI',
    );
    const maHV = (dm02MaHV.value || '').trim();
    const show = coGoi && !maHV;
    dm02KhachMoi.classList.toggle('hidden', !show);
    dm02KhachMoi.querySelectorAll('input, select').forEach((el) => {
      if (el.name === 'email') return;
      el.required = show;
    });
  }

  function refreshTatCaDong() {
    if (!dm02Dong) return;
    for (const div of dm02Dong.children) {
      const loaiSel = div.querySelector('.m4-line-loai');
      const hangSel = div.querySelector('.m4-line-hang');
      const qtyInput = div.querySelector('.m4-line-soluong');
      if (!loaiSel || !hangSel || !qtyInput) continue;
      const loai = loaiSel.value;
      const currentHang = hangSel.value;
      hangSel.innerHTML = buildItemOptions(loai, currentHang);
      if (!hangSel.value && hangSel.options.length) hangSel.selectedIndex = 0;
      if (loai === 'GOI') {
        qtyInput.value = '1';
        qtyInput.disabled = true;
      } else {
        qtyInput.disabled = false;
      }
      updateLine(div);
    }
    updateTamTinh();
    updateKhachMoi();
    updateRemoveButtons();
  }

  function taoDong(loai = 'SP') {
    const div = document.createElement('div');
    div.className = 'm4-line';
    div.innerHTML = `
      <label>Loại
        <select class="m4-line-loai">
          <option value="SP"${loai === 'SP' ? ' selected' : ''}>Sản phẩm</option>
          <option value="GOI"${loai === 'GOI' ? ' selected' : ''}>Gói dịch vụ</option>
        </select>
      </label>
      <label>Mặt hàng
        <select class="m4-line-hang">${buildItemOptions(loai)}</select>
      </label>
      <label>Số lượng
        <input class="m4-line-soluong" type="number" min="1" step="1" value="1" />
      </label>
      <div class="line-meta"></div>
      <button type="button" class="btn danger m4-line-xoa">Xóa</button>
    `;

    const loaiSel = div.querySelector('.m4-line-loai');
    const hangSel = div.querySelector('.m4-line-hang');
    const qtyInput = div.querySelector('.m4-line-soluong');

    loaiSel?.addEventListener('change', () => {
      hangSel.innerHTML = buildItemOptions(loaiSel.value);
      if (hangSel.options.length) hangSel.selectedIndex = 0;
      if (loaiSel.value === 'GOI') {
        qtyInput.value = '1';
        qtyInput.disabled = true;
      } else {
        qtyInput.disabled = false;
      }
      updateLine(div);
      updateTamTinh();
      updateKhachMoi();
    });

    hangSel?.addEventListener('change', () => {
      updateLine(div);
      updateTamTinh();
    });

    qtyInput?.addEventListener('input', () => {
      if (loaiSel.value === 'GOI') {
        qtyInput.value = '1';
      }
      updateLine(div);
      updateTamTinh();
    });

    div.querySelector('.m4-line-xoa')?.addEventListener('click', () => {
      if (dm02Dong.children.length <= 1) return;
      div.remove();
      refreshTatCaDong();
    });

    return div;
  }

  function themDong(loai = 'SP') {
    if (!dm02Dong) return;
    const div = taoDong(loai);
    dm02Dong.appendChild(div);
    if (loai === 'GOI') {
      div.querySelector('.m4-line-soluong').value = '1';
      div.querySelector('.m4-line-soluong').disabled = true;
    }
    updateLine(div);
    updateTamTinh();
    updateKhachMoi();
    updateRemoveButtons();
  }

  document.getElementById('btnM4Dm02ThemDong')?.addEventListener('click', () => themDong('SP'));
  dm02MaHV?.addEventListener('input', updateKhachMoi);
  dm02MaCN?.addEventListener('change', async () => {
    const maCN = Number(dm02MaCN.value);
    if (!maCN) return;
    if (dm02TamTinh) dm02TamTinh.textContent = 'Đang tải danh mục...';
    try {
      await loadDanhMuc(maCN);
    } catch (err) {
      showErr(dm02Result, err);
    }
  });

  function renderHoaDonResult(data) {
    if (!dm02Result) return;
    dm02Result.innerHTML = '';
    showMsg(dm02Result, data.message, 'ok');

    const hd = data.hoaDon || {};
    const laHoiVien = hd.MaHV !== null && hd.MaHV !== undefined;
    renderKV(dm02Result, [
      ['Mã hóa đơn', data.maHD, true],
      ['Ngày lập', hd.NgayLap],
      ['Chi nhánh', hd.TenCN ? `${hd.MaCN} - ${hd.TenCN}` : hd.MaCN],
      ['Nhân viên lập hóa đơn', hd.TenNV ? `${hd.MaNVLap} - ${hd.TenNV}` : hd.MaNVLap],
      ['Hội viên', laHoiVien ? `#${hd.MaHV} - ${hd.HoTenHV || ''}` : 'Khách vãng lai'],
      ['Hạng thành viên', hd.TenHang],
      ['Hình thức thanh toán', hd.HinhThucThanhToan],
      ['Tổng tiền hàng', formatVND(data.tongTienHang)],
      ['Giảm giá theo hạng', formatVND(data.giamGia)],
      ['Số tiền thanh toán', formatVND(data.soTienThanhToan)],
      ['Điểm cộng thêm', data.soDiem ?? 0],
      ['Điểm tích lũy sau giao dịch', hd.DiemTichLuy],
    ]);

    appendHeading(dm02Result, 'Chi tiết hóa đơn');
    const chiTietWrap = document.createElement('div');
    renderTable(chiTietWrap, data.chiTiet || [], {
      columns: ['STT', 'Loai', 'MaHang', 'TenHang', 'SoLuong', 'DonGia', 'ThanhTien'],
      labels: {
        STT: 'STT',
        Loai: 'Loại',
        MaHang: 'Mã hàng',
        TenHang: 'Tên hàng',
        SoLuong: 'Số lượng',
        DonGia: 'Đơn giá',
        ThanhTien: 'Thành tiền',
      },
      empty: 'Không có chi tiết hóa đơn.',
    });
    dm02Result.appendChild(chiTietWrap);

    if ((data.goiDaMua || []).length) {
      appendHeading(dm02Result, 'Gói dịch vụ đã kích hoạt');
      const goiWrap = document.createElement('div');
      renderTable(goiWrap, data.goiDaMua, {
        columns: ['MaGoiDM', 'MaGoi', 'TenGoi', 'ThoiHan', 'NgayBatDau', 'NgayHetHan', 'TrangThai'],
        labels: {
          MaGoiDM: 'Mã gói đã mua',
          MaGoi: 'Mã gói',
          TenGoi: 'Tên gói',
          ThoiHan: 'Thời hạn (tháng)',
          NgayBatDau: 'Ngày bắt đầu',
          NgayHetHan: 'Ngày hết hạn',
          TrangThai: 'Trạng thái',
        },
      });
      dm02Result.appendChild(goiWrap);
    }

    if ((data.tonKhoSau || []).length) {
      appendHeading(dm02Result, 'Tồn kho còn lại sau giao dịch');
      const tonWrap = document.createElement('div');
      renderTable(tonWrap, data.tonKhoSau, {
        columns: ['MaSP', 'TenSP', 'MaCN', 'SoLuongTon'],
        labels: {
          MaSP: 'Mã SP',
          TenSP: 'Sản phẩm',
          MaCN: 'Mã CN',
          SoLuongTon: 'Số lượng tồn',
        },
      });
      dm02Result.appendChild(tonWrap);
    }
  }

  dm02Form?.addEventListener('submit', async (e) => {
    e.preventDefault();
    const btn = dm02Form.querySelector('button[type="submit"]');
    if (!dm02Dong) return;

    const dong = [...dm02Dong.children].map((div) => {
      const loai = div.querySelector('.m4-line-loai')?.value;
      const maHang = Number(div.querySelector('.m4-line-hang')?.value);
      const soLuong =
        loai === 'GOI' ? 1 : Number(div.querySelector('.m4-line-soluong')?.value);
      return loai === 'GOI'
        ? { loai: 'GOI', maGoi: maHang, soLuong: 1 }
        : { loai: 'SP', maSP: maHang, soLuong };
    });

    if (!dong.length) {
      showMsg(dm02Result, 'Hóa đơn phải có ít nhất một dòng sản phẩm hoặc gói dịch vụ.', 'err');
      return;
    }

    const maHVRaw = (dm02MaHV?.value || '').trim();
    const payload = {
      maCN: Number(dm02MaCN?.value),
      maNVLap: Number(dm02MaNVLap?.value),
      hinhThucThanhToan: document.getElementById('m4Dm02HinhThuc')?.value || 'Tiền mặt',
      maHV: maHVRaw ? Number(maHVRaw) : null,
      dong,
    };

    const coGoi = dong.some((d) => d.loai === 'GOI');
    if (!payload.maHV && coGoi && dm02KhachMoi) {
      const lay = (name) =>
        dm02KhachMoi.querySelector(`[name="${name}"]`)?.value?.trim() || '';
      payload.hoTenHV = lay('hoTenHV');
      payload.gioiTinh = lay('gioiTinh');
      payload.ngaySinh = lay('ngaySinh');
      payload.cccd = lay('cccd');
      payload.sdtHV = lay('sdtHV');
      payload.email = lay('email');
    }

    setBusy(btn, true, 'Đang lập hóa đơn...');
    try {
      const data = await api('/api/m4/lap-hoa-don', {
        method: 'POST',
        body: JSON.stringify(payload),
      });
      renderHoaDonResult(data);
      try {
        await loadDanhMuc(payload.maCN);
      } catch (reloadErr) {
        console.error('Không tải lại được danh mục sau khi lập hóa đơn:', reloadErr);
      }
    } catch (err) {
      showErr(dm02Result, err);
    } finally {
      setBusy(btn, false);
    }
  });

  // ==================================================================
  // DM-14: Báo cáo doanh thu
  // ==================================================================
  function buildReportParams(form, includeCapDo) {
    const fd = formDataObj(form);
    const params = new URLSearchParams();
    params.set('tuNgay', fd.tuNgay || '');
    params.set('denNgay', fd.denNgay || '');
    if (includeCapDo) params.set('capDo', fd.capDo || 'THANG');
    if (fd.maCN) params.set('maCN', fd.maCN);
    return params;
  }

  function renderDoanhThuResult(data) {
    if (!dm14Result) return;
    dm14Result.innerHTML = '';
    const summary = document.createElement('div');
    summary.className = 'note-box';
    summary.innerHTML =
      `<p><strong>Tổng doanh thu:</strong> ${esc(formatVND(data.tongDoanhThu))}` +
      ` &nbsp;·&nbsp; <strong>Tổng số hóa đơn:</strong> ${esc(formatNumber(data.tongHoaDon))}` +
      ` &nbsp;·&nbsp; <strong>Số dòng:</strong> ${esc(formatNumber((data.rows || []).length))}</p>`;
    dm14Result.appendChild(summary);

    const wrap = document.createElement('div');
    renderTable(wrap, data.rows || [], {
      columns: ['MaCN', 'CapDoBaoCao', 'KyBaoCao', 'SoHoaDon', 'TongDoanhThu'],
      labels: {
        MaCN: 'Mã CN',
        CapDoBaoCao: 'Cấp độ',
        KyBaoCao: 'Kỳ báo cáo',
        SoHoaDon: 'Số hóa đơn',
        TongDoanhThu: 'Tổng doanh thu',
      },
      empty: 'Không có doanh thu trong khoảng thời gian đã chọn.',
    });
    dm14Result.appendChild(wrap);
  }

  dm14Form?.addEventListener('submit', async (e) => {
    e.preventDefault();
    const btn = dm14Form.querySelector('button[type="submit"]');
    setBusy(btn, true, 'Đang lấy báo cáo...');
    try {
      const params = buildReportParams(dm14Form, true);
      const data = await api(`/api/m4/bao-cao-doanh-thu?${params.toString()}`);
      renderDoanhThuResult(data);
      if (dm14DoiSoat) dm14DoiSoat.innerHTML = '';
    } catch (err) {
      if (dm14Result) {
        dm14Result.innerHTML = '';
        showErr(dm14Result, err);
      }
    } finally {
      setBusy(btn, false);
    }
  });

  document.getElementById('btnM4Dm14DoiSoat')?.addEventListener('click', async () => {
    if (!dm14Form || !dm14DoiSoat) return;
    const btn = document.getElementById('btnM4Dm14DoiSoat');
    setBusy(btn, true, 'Đang đối soát...');
    try {
      const fd = formDataObj(dm14Form);
      const params = new URLSearchParams({
        tuNgay: fd.tuNgay || '',
        denNgay: fd.denNgay || '',
      });
      const data = await api(`/api/m4/doi-soat-doanh-thu?${params.toString()}`);
      dm14DoiSoat.innerHTML = '';
      showMsg(dm14DoiSoat, data.message, data.khop ? 'ok' : 'err');
      if ((data.rows || []).length) {
        const wrap = document.createElement('div');
        renderTable(wrap, data.rows, {
          columns: [
            'MaCN',
            'Ngay',
            'DoanhThuGoc',
            'DoanhThuTongHop',
            'SoHoaDonGoc',
            'SoHoaDonTongHop',
          ],
          labels: {
            MaCN: 'Mã CN',
            Ngay: 'Ngày',
            DoanhThuGoc: 'Doanh thu gốc',
            DoanhThuTongHop: 'Doanh thu tổng hợp',
            SoHoaDonGoc: 'Số HĐ gốc',
            SoHoaDonTongHop: 'Số HĐ tổng hợp',
          },
          rowClass: () => 'hl-bad',
        });
        dm14DoiSoat.appendChild(wrap);
      }
    } catch (err) {
      dm14DoiSoat.innerHTML = '';
      showErr(dm14DoiSoat, err);
    } finally {
      setBusy(btn, false);
    }
  });

  // ==================================================================
  // DM-15: Báo cáo tỷ lệ lấp đầy theo khung giờ
  // ==================================================================
  function renderLapDayResult(data) {
    if (!dm15Result) return;
    dm15Result.innerHTML = '';
    const rows = data.rows || [];
    if (!rows.length) {
      showMsg(dm15Result, 'Không có dữ liệu lượt vào phòng trong khoảng thời gian đã chọn.', 'info');
      return;
    }

    const maxTyLe = Math.max(...rows.map((r) => Number(r.TyLeLapDay || 0)));
    const caoNhat = data.caoNhat || null;
    const summary = document.createElement('div');
    summary.className = 'note-box';
    summary.innerHTML =
      `<p><strong>Số dòng:</strong> ${esc(formatNumber(rows.length))}` +
      (caoNhat
        ? ` &nbsp;·&nbsp; <strong>Khung giờ cao điểm:</strong> ${esc(formatHour(caoNhat.KhungGio))}` +
          ` tại ${esc(caoNhat.TenCN || `CN ${caoNhat.MaCN}`)}` +
          ` — <strong>${esc(Number(caoNhat.TyLeLapDay).toLocaleString('vi-VN'))}%</strong>`
        : '') +
      `</p>`;
    dm15Result.appendChild(summary);

    const rowsHienThi = rows.map((r) => ({
      ...r,
      KhungGioText: formatHour(r.KhungGio),
    }));
    const wrap = document.createElement('div');
    renderTable(wrap, rowsHienThi, {
      columns: ['MaCN', 'TenCN', 'KhungGioText', 'SoHoiVienCoMat', 'TyLeLapDay'],
      labels: {
        MaCN: 'Mã CN',
        TenCN: 'Chi nhánh',
        KhungGioText: 'Khung giờ',
        SoHoiVienCoMat: 'Số hội viên có mặt',
        TyLeLapDay: 'Tỷ lệ lấp đầy (%)',
      },
      rowClass: (r) => (Number(r.TyLeLapDay) === maxTyLe ? 'hl' : ''),
      empty: 'Không có dữ liệu lượt vào phòng trong khoảng thời gian đã chọn.',
    });
    dm15Result.appendChild(wrap);
  }

  dm15Form?.addEventListener('submit', async (e) => {
    e.preventDefault();
    const btn = dm15Form.querySelector('button[type="submit"]');
    setBusy(btn, true, 'Đang lấy báo cáo...');
    try {
      const params = buildReportParams(dm15Form, false);
      const data = await api(`/api/m4/bao-cao-ty-le-lap-day?${params.toString()}`);
      renderLapDayResult(data);
    } catch (err) {
      if (dm15Result) {
        dm15Result.innerHTML = '';
        showErr(dm15Result, err);
      }
    } finally {
      setBusy(btn, false);
    }
  });

  // Reports are read-only. Load each once when its tab becomes active so the
  // panel is visibly connected on entry; changes still require a form submit.
  window.addEventListener('fitlife:home', (event) => {
    const tab = event.detail?.tab;
    if (tab === 'm4-bao-cao-doanh-thu' && !loadedReports.has(tab) && dm14Form) {
      loadedReports.add(tab);
      dm14Form.requestSubmit();
    }
    if (tab === 'm4-bao-cao-lap-day' && !loadedReports.has(tab) && dm15Form) {
      loadedReports.add(tab);
      dm15Form.requestSubmit();
    }
  });
  window.addEventListener('fitlife:refresh', () => {
    if (document.getElementById('view-home')?.classList.contains('hidden')) return;
    const tab = document.querySelector('[data-tab-panel]:not(.hidden)')?.dataset.tabPanel;
    if (tab === 'm4-lap-hoa-don') {
      khoiTaoDanhMuc();
    } else if (tab === 'm4-bao-cao-doanh-thu') {
      dm14Form?.requestSubmit();
    } else if (tab === 'm4-bao-cao-lap-day') {
      dm15Form?.requestSubmit();
    }
  });

  // ==================================================================
  // Tải danh mục ban đầu + khi đổi chi nhánh
  // ==================================================================
  async function loadDanhMuc(maCN) {
    const qs = maCN ? `?maCN=${encodeURIComponent(maCN)}` : '';
    const data = await api(`/api/m4/danh-muc${qs}`);
    meta = data;
    renderNhanVien();
    refreshTatCaDong();
  }

  async function khoiTaoDanhMuc() {
    try {
      const data = await api('/api/m4/danh-muc');
      meta = data;

      fillSelect(dm02MaCN, data.chiNhanh || [], 'MaCN', (cn) => `${cn.MaCN} - ${cn.TenCN}`);
      if (dm02MaCN && dm02MaCN.options.length) dm02MaCN.selectedIndex = 0;

      for (const sel of [dm14MaCN, dm15MaCN]) {
        fillSelect(sel, data.chiNhanh || [], 'MaCN', (cn) => `${cn.MaCN} - ${cn.TenCN}`, 'Tất cả chi nhánh');
        if (sel && data.chiNhanh?.length) {
          const first = String(data.chiNhanh[0].MaCN);
          if ([...sel.options].some((o) => o.value === first)) sel.value = first;
        }
      }

      const maCN = Number(dm02MaCN?.value);
      if (maCN) {
        await loadDanhMuc(maCN);
        if (dm02Dong && dm02Dong.children.length === 0) themDong('SP');
      } else {
        renderNhanVien();
        themDong('SP');
      }
    } catch (err) {
      if (dm02Result) showErr(dm02Result, err);
    }
  }

  khoiTaoDanhMuc();
}
