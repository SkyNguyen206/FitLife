import { api, esc, showMsg, showErr, setBusy, renderTable, formDataObj, fmtDate } from './common.js';

/**
 * M1/V5 (Tài) - nguồn runtime chính.
 * DM-09: Tra cứu CN công tác tại ngày D (fn_XacDinhChiNhanhTaiNgay)
 * DM-10: Điều chuyển nhân viên (sp_DieuChuyenNhanVien)
 * DM-11: Tính hoa hồng PT theo kỳ (sp_TinhHoaHongPT)
 * DM-12: Xóa kết quả hoa hồng kỳ chưa chốt (DELETE dbo.HoaHongPT)
 * DM-13: Chốt kỳ hoa hồng (sp_ChotKyHoaHong)
 * KT-06: Đối soát baseline/optimized (hỗ trợ, không phải DM riêng)
 * Phụ trợ M1/V5: demo trigger TRG_MucHoaHongPT_AppendOnly (không thuộc DM-09..13)
 */
export function initModule1() {
function kyFromForm() {
  return { thang: Number(document.getElementById('kyThang').value), nam: Number(document.getElementById('kyNam').value) };
}

function showM1Error(el, err) {
  const message = err?.data?.error || err?.message || String(err);
  const friendlyMessages = [
    [/RB-03\/14:|RB-03\/09:/, 'Chi nhánh này hiện không hoạt động. Chọn chi nhánh khác.'],
    [/RB-09: MaNV khong ton tai/i, 'Không tìm thấy nhân viên này. Kiểm tra lại mã nhân viên.'],
    [/RB-09: MaCNMoi khong ton tai/i, 'Không tìm thấy chi nhánh này. Kiểm tra lại mã chi nhánh.'],
    [/RB-08\/18:/, 'Nhân viên này hiện không có nơi làm việc để chuyển.'],
    [/RB-15: Ngày hiệu lực phải sau/i, 'Ngày bắt đầu mới phải sau ngày bắt đầu công việc hiện tại.'],
    [/RB-15: Ngày hiệu lực không được/i, 'Ngày bắt đầu không được nằm trong tương lai.'],
    [/RB-16: Không được điều chuyển/i, 'Không thể chuyển nhân viên trong tháng đã xác nhận.'],
    [/RB-18: HLV con lich PT/i, 'Chưa thể chuyển nhân viên vì còn lịch huấn luyện đã đặt.'],
    [/RB-16\/29:|RB-29:/, 'Tháng này đã được xác nhận nên không thể thay đổi.'],
    [/RB-23: Thang\/Nam/i, 'Tháng hoặc năm chưa hợp lệ.'],
    [/RB-23: Ky hoa hong chua ton tai/i, 'Chưa có dữ liệu cho tháng này.'],
    [/RB-25:/, 'Chưa có mức hoa hồng áp dụng cho tháng này.'],
    [/RB-24\/27:/, 'Mức hoa hồng đã lưu không thể sửa hoặc xóa.'],
    [/Violation of UNIQUE KEY constraint/i, 'Đã có mức hoa hồng bắt đầu từ ngày này. Hãy chọn ngày khác.'],
  ];
  const friendly = friendlyMessages.find(([pattern]) => pattern.test(message))?.[1];
  if (friendly) showMsg(el, friendly, 'err');
  else showErr(el, err);
}

async function loadMetaM1() {
  try {
    const data = await api('/api/meta');
    renderTable(document.getElementById('rateTable'), data.mucHoaHong, {
      labels: { NgayApDung: 'Áp dụng từ ngày', SoTien: 'Hoa hồng mỗi buổi (đồng)' },
      empty: 'Chưa có mức hoa hồng nào.',
    });
    if (data.mucHoaHong?.[0]?.NgayApDung) {
      document.getElementById('rateTestDate').value = String(data.mucHoaHong[0].NgayApDung).slice(0, 10);
    }
  } catch (err) {
    showM1Error(document.getElementById('rateTable'), err);
  }
}

// DM-09: Tra cứu chi nhánh công tác tại ngày D (KB-08/V5, KT-06)
async function runLookup(maNV, ngay) {
  const el = document.getElementById('lookupResult');
  showMsg(el, 'Đang tìm thông tin...');
  try {
    const data = await api(`/api/m1/lich-su-cong-tac?maNV=${encodeURIComponent(maNV)}&ngay=${encodeURIComponent(ngay)}`);
    const maCN = data.maCNTaiNgay === null
      ? 'chưa có thông tin nơi làm việc'
      : `Chi nhánh ${esc(data.maCNTaiNgay)}`;
    const displayRows = data.lichSu.map((r) => ({
      MaNV: r.MaNV,
      HoTen: r.HoTen,
      MaCN: r.MaCN,
      TenCN: r.TenCN,
      NgayBatDau: fmtDate(r.NgayBatDau),
      NgayKetThuc: r.NgayKetThuc ? fmtDate(r.NgayKetThuc) : 'Hiện tại',
      TinhTrang: r.TinhTrang === 'Đang mở' ? 'Đang làm việc' : 'Đã kết thúc',
      _active: String(data.ngay) >= String(r.NgayBatDau).slice(0, 10)
        && String(data.ngay) <= (r.NgayKetThuc ? String(r.NgayKetThuc).slice(0, 10) : '9999-12-31'),
    }));
    let html = `<div class="msg ok">Nhân viên số <strong>${esc(data.maNV)}</strong>, ngày <strong>${esc(fmtDate(data.ngay))}</strong>: ${maCN}.</div>`;
    html += `<div class="subhead">Các nơi làm việc đã ghi nhận</div>`;
    el.innerHTML = html;
    const tableDiv = document.createElement('div');
    el.appendChild(tableDiv);
    renderTable(tableDiv, displayRows, {
      columns: ['MaNV', 'HoTen', 'MaCN', 'TenCN', 'NgayBatDau', 'NgayKetThuc', 'TinhTrang'],
      labels: { MaNV: 'Mã nhân viên', HoTen: 'Họ tên', MaCN: 'Mã chi nhánh', TenCN: 'Chi nhánh', NgayBatDau: 'Từ ngày', NgayKetThuc: 'Đến ngày', TinhTrang: 'Tình trạng' },
      rowClass: (r) => r._active ? 'hl' : '',
      empty: 'Chưa có nơi làm việc nào được ghi nhận.',
    });
    return data;
  } catch (err) {
    showM1Error(el, err);
  }
}
async function handleLookup(e) {
  e.preventDefault();
  const { maNV, ngay } = formDataObj(e.target);
  await runLookup(maNV, ngay);
}

// DM-10: Điều chuyển nhân viên (KB-08/V5, KT-06)
async function handleTransfer(e) {
  e.preventDefault();
  const el = document.getElementById('transferResult');
  const btn = e.submitter;
  setBusy(btn, true, 'Đang chạy...');
  showMsg(el, 'Đang lưu thay đổi...');
  const body = formDataObj(e.target);
  try {
    const data = await api('/api/m1/dieu-chuyen', { method: 'POST', body: JSON.stringify(body) });
    let html = `<div class="msg ok">${esc(data.message)}</div><div class="subhead">Nơi làm việc gần đây</div>`;
    el.innerHTML = html;
    const tableDiv = document.createElement('div');
    el.appendChild(tableDiv);
    const displayRows = data.lichSuSau.map((r) => ({
      MaNV: r.MaNV,
      MaCN: r.MaCN,
      NgayBatDau: fmtDate(r.NgayBatDau),
      NgayKetThuc: r.NgayKetThuc ? fmtDate(r.NgayKetThuc) : 'Hiện tại',
      _current: r.NgayKetThuc === null,
    }));
    renderTable(tableDiv, displayRows, {
      columns: ['MaNV', 'MaCN', 'NgayBatDau', 'NgayKetThuc'],
      labels: { MaNV: 'Mã nhân viên', MaCN: 'Mã chi nhánh', NgayBatDau: 'Từ ngày', NgayKetThuc: 'Đến ngày' },
      rowClass: (r) => r._current ? 'good' : '',
    });
  } catch (err) {
    showM1Error(el, err);
  } finally {
    setBusy(btn, false);
  }
}

// Phụ trợ M1/V5: quản lý mức hoa hồng + minh họa TRG_MucHoaHongPT_AppendOnly (không thuộc DM-09..13)
async function handleAddRate(e) {
  e.preventDefault();
  const el = document.getElementById('rateResult');
  showMsg(el, 'Đang thêm mức hoa hồng...');
  try {
    const data = await api('/api/m1/muc-hoa-hong', { method: 'POST', body: JSON.stringify(formDataObj(e.target)) });
    showMsg(el, data.message, 'ok');
    await loadMetaM1();
  } catch (err) { showM1Error(el, err); }
}
async function handleRateUpdate() {
  const el = document.getElementById('rateResult');
  showMsg(el, 'Đang thử sửa mức đã lưu...');
  try {
    const data = await api('/api/m1/muc-hoa-hong/demo-update', {
      method: 'POST',
      body: JSON.stringify({ ngayApDung: document.getElementById('rateTestDate').value, soTienMoi: document.getElementById('rateTestMoney').value })
    });
    showMsg(el, data.message, 'ok');
  } catch (err) { showM1Error(el, err); }
}
async function handleRateDelete() {
  const el = document.getElementById('rateResult');
  showMsg(el, 'Đang thử xóa mức đã lưu...');
  try {
    const data = await api('/api/m1/muc-hoa-hong/demo-delete', {
      method: 'POST',
      body: JSON.stringify({ ngayApDung: document.getElementById('rateTestDate').value })
    });
    showMsg(el, data.message, 'ok');
  } catch (err) { showM1Error(el, err); }
}

// Hoa hồng theo kỳ
// DM-11: Tính hoa hồng PT theo kỳ
async function handleTinhKy() {
  const el = document.getElementById('kyResult');
  const { thang, nam } = kyFromForm();
  const btn = document.getElementById('btnTinh');
  setBusy(btn, true);
  showMsg(el, `Đang tính hoa hồng tháng ${thang}/${nam}...`);
  try {
    const data = await api('/api/m1/tinh-hoa-hong', { method: 'POST', body: JSON.stringify({ thang, nam }) });
    showMsg(el, data.message, 'ok');
    await handleXemKy();
  } catch (err) { showM1Error(el, err); }
  finally { setBusy(btn, false); }
}

async function handleXemKy() {
  const el = document.getElementById('kyResult');
  const summaryEl = document.getElementById('kySummary');
  const tableEl = document.getElementById('kyTable');
  const { thang, nam } = kyFromForm();
  showMsg(el, `Đang tải kết quả tháng ${thang}/${nam}...`);
  try {
    const data = await api(`/api/m1/hoa-hong?thang=${thang}&nam=${nam}`);
    const ky = data.ky;
    if (!ky) {
      showMsg(el, `Chưa có kết quả cho tháng ${thang}/${nam}.`, 'err');
      summaryEl.innerHTML = ''; tableEl.innerHTML = '';
      return null;
    }
    const daXacNhan = ky.TrangThai === 'Đã chốt';
    const badge = daXacNhan ? '<span class="badge err">Đã xác nhận</span>' : '<span class="badge ok">Chưa xác nhận</span>';
    el.innerHTML = `<div class="msg ok">Tháng <strong>${esc(ky.Thang)}/${esc(ky.Nam)}</strong> — Tình trạng: ${badge} — Ngày áp dụng mức hoa hồng: ${esc(fmtDate(ky.NgayApDung))}.</div>`;
    const statKy = document.getElementById('statKy'); if (statKy) statKy.textContent = daXacNhan ? 'Đã xác nhận' : 'Chưa xác nhận';
    const statKySub = document.getElementById('statKySub'); if (statKySub) statKySub.textContent = `Tháng ${ky.Thang}/${ky.Nam}`;
    const s = data.summary || {};
    summaryEl.innerHTML = `<div class="kv">
      <div class="k">Số huấn luyện viên được tính</div><div><strong>${esc(s.SoDong ?? 0)}</strong></div>
      <div class="k">Tổng số buổi</div><div><strong>${esc(Number(s.TongSoBuoi||0).toLocaleString('vi-VN'))}</strong></div>
      <div class="k">Tổng tiền hoa hồng</div><div><strong>${esc(Number(s.TongTien||0).toLocaleString('vi-VN'))}</strong></div>
    </div>`;
    renderTable(tableEl, data.rows, {
      labels: { MaHLV: 'Mã huấn luyện viên', HoTen: 'Họ tên', MaCN: 'Mã chi nhánh', TenCN: 'Chi nhánh', Thang: 'Tháng', Nam: 'Năm', SoBuoi: 'Số buổi hoàn thành', MucHoaHongApDung: 'Mức hoa hồng áp dụng', TongHoaHong: 'Tổng tiền hoa hồng' },
      rowClass: (r) => Number(r.MaHLV) === 1 ? 'hl' : '',
      empty: 'Chưa có kết quả cho tháng này. Chọn "Tính hoa hồng" để tạo kết quả.',
    });
    return data;
  } catch (err) {
    showM1Error(el, err); summaryEl.innerHTML = ''; tableEl.innerHTML = '';
  }
}

// DM-13: Chốt kỳ hoa hồng
async function handleChotKy() {
  const el = document.getElementById('kyResult');
  const { thang, nam } = kyFromForm();
  if (!confirm(`Xác nhận hoa hồng tháng ${thang}/${nam}? Sau khi xác nhận, không thể tính lại hoặc xóa kết quả.`)) return;
  showMsg(el, `Đang xác nhận tháng ${thang}/${nam}...`);
  try {
    const data = await api('/api/m1/chot-ky', { method: 'POST', body: JSON.stringify({ thang, nam }) });
    showMsg(el, data.message, 'ok');
    await handleXemKy();
  } catch (err) { showM1Error(el, err); }
}

// DM-12: Xóa kết quả hoa hồng kỳ chưa chốt
async function handleXoaKy() {
  const el = document.getElementById('kyResult');
  const { thang, nam } = kyFromForm();
  if (!confirm(`Xóa toàn bộ kết quả hoa hồng tháng ${thang}/${nam}? Chỉ có thể xóa tháng chưa được xác nhận.`)) return;
  showMsg(el, `Đang xóa kết quả tháng ${thang}/${nam}...`);
  try {
    const data = await api(`/api/m1/hoa-hong?thang=${thang}&nam=${nam}`, { method: 'DELETE' });
    showMsg(el, data.message, 'ok');
    await handleXemKy();
  } catch (err) { showM1Error(el, err); }
}

// Đối soát
function buildSqlText(mode, table, tu, den) {
  if (mode === 'baseline') {
    return `-- Baseline (sai RB-21): gán theo lh.MaCN\nSELECT lh.MaHLV, lh.MaCN, COUNT(*) AS SoBuoi\nFROM dbo.${table} AS lh\nWHERE lh.TrangThai = N'Đã hoàn thành'\n  AND lh.ThoiGianBatDau >= '${tu}'\n  AND lh.ThoiGianBatDau <  '${den}'\nGROUP BY lh.MaHLV, lh.MaCN\nORDER BY lh.MaHLV, lh.MaCN;`;
  }
  return `-- Sau tối ưu (đúng RB-21): gom HLV/ngày rồi JOIN lịch sử công tác\n;WITH TheoNgay AS (\n    SELECT lh.MaHLV, CAST(lh.ThoiGianBatDau AS DATE) AS NgayDay, COUNT(*) AS SoBuoiNgay\n    FROM dbo.${table} AS lh\n    WHERE lh.TrangThai = N'Đã hoàn thành'\n      AND lh.ThoiGianBatDau >= '${tu}' AND lh.ThoiGianBatDau < '${den}'\n    GROUP BY lh.MaHLV, CAST(lh.ThoiGianBatDau AS DATE)\n)\nSELECT t.MaHLV, c.MaCN, SUM(t.SoBuoiNgay) AS SoBuoi\nFROM TheoNgay AS t\nJOIN dbo.LichSuCongTac AS c\n  ON c.MaNV = t.MaHLV\n AND c.NgayBatDau <= t.NgayDay\n AND (c.NgayKetThuc IS NULL OR c.NgayKetThuc >= t.NgayDay)\nGROUP BY t.MaHLV, c.MaCN\nORDER BY t.MaHLV, c.MaCN;`;
}

async function runKT06(tu, den, thang, nam) {
  const el = document.getElementById('kt06Result');
  const baseEl = document.getElementById('kt06Baseline');
  const optEl = document.getElementById('kt06Optimized');
  const cmpEl = document.getElementById('kt06Compare');
  const transferEl = document.getElementById('kt06Transfers');
  const hoaHongEl = document.getElementById('kt06HoaHong');
  const kpiEl = document.getElementById('kt06Kpis');
  const mismatchEl = document.getElementById('kt06Mismatch');
  const btn = document.getElementById('btnRunKT06');
  const expectedStart = `${String(nam).padStart(4, '0')}-${String(thang).padStart(2, '0')}-01`;
  const expectedEndDate = new Date(`${expectedStart}T00:00:00Z`);
  expectedEndDate.setUTCMonth(expectedEndDate.getUTCMonth() + 1);
  const expectedEnd = expectedEndDate.toISOString().slice(0, 10);
  if (tu !== expectedStart || den !== expectedEnd) {
    showM1Error(el, new Error(`Khoảng ngày đối soát phải trùng kỳ hoa hồng ${thang}/${nam}: ${fmtDate(expectedStart)} đến trước ${fmtDate(expectedEnd)}.`));
    return;
  }
  setBusy(btn, true, 'Đang chạy...');
  showMsg(el, 'Đang so sánh kết quả...');
  baseEl.innerHTML = ''; optEl.innerHTML = ''; cmpEl.innerHTML = '';
  if (kpiEl) kpiEl.innerHTML = '';
  if (mismatchEl) mismatchEl.innerHTML = '';
  if (transferEl) transferEl.innerHTML = '';
  if (hoaHongEl) hoaHongEl.innerHTML = '';
  try {
    const data = await api(`/api/m1/kt06/compare?tu=${encodeURIComponent(tu)}&den=${encodeURIComponent(den)}&thang=${encodeURIComponent(thang)}&nam=${encodeURIComponent(nam)}`);
    const c = data.compare;
    document.getElementById('sqlBaseline').textContent = buildSqlText('baseline', data.bookingTable, tu, den);
    document.getElementById('sqlOptimized').textContent = buildSqlText('optimized', data.bookingTable, tu, den);

    const ok = c.soDongLech === 0;
    const differentGroups = c.baselineVsOptimized.onlyInA.length + c.baselineVsOptimized.onlyInB.length;
    el.innerHTML = `<div class="msg ${ok ? 'ok' : 'err'}">
      <strong>${ok ? 'Kết quả khớp' : 'Phát hiện sai lệch'}</strong>
      <span class="muted"> — Kỳ ${esc(thang)}/${esc(nam)}, ngày ${esc(fmtDate(tu))} đến trước ${esc(fmtDate(den))}.</span><br/>
      ${ok
        ? 'Cách tính theo ngày làm việc trùng với HoaHongPT đã lưu.'
        : `Cách tính theo ngày làm việc có ${esc(c.soDongLech)} dòng khác với HoaHongPT đã lưu.`}
    </div>`;
    if (kpiEl) {
      kpiEl.innerHTML = `
        <div class="kt06-kpi"><span class="label">Buổi hoàn thành đã đối soát</span><strong>${esc(data.baseline.rowCount)}</strong><small>nhóm theo lịch hẹn</small></div>
        <div class="kt06-kpi"><span class="label">Nhóm theo nơi làm việc</span><strong>${esc(data.optimized.rowCount)}</strong><small>theo lịch công tác tại ngày dạy</small></div>
        <div class="kt06-kpi ${differentGroups === 0 ? 'good' : 'bad'}"><span class="label">Khác nhau hai cách tính</span><strong>${esc(differentGroups)}</strong><small>${differentGroups === 0 ? 'Không phát hiện sai lệch' : 'Cần xem chi tiết'}</small></div>
        <div class="kt06-kpi ${ok ? 'good' : 'bad'}"><span class="label">Khác với HoaHongPT</span><strong>${esc(c.soDongLech)}</strong><small>${ok ? 'Kết quả đã khớp' : 'Cần kiểm tra lại'}</small></div>`;
    }
    if (mismatchEl) {
      renderTable(mismatchEl, c.storedDifferences || [], {
        labels: {
          MaHLV: 'Mã huấn luyện viên',
          MaCN: 'Chi nhánh',
          SoBuoi: 'Số buổi',
          ViTri: 'Loại sai lệch',
        },
        rowClass: () => 'hl-bad',
        empty: 'Không có sai lệch: kết quả theo ngày làm việc khớp HoaHongPT đã lưu.',
      });
    }
    const statRows = document.getElementById('statRows'); if (statRows) statRows.textContent = data.optimized.rowCount;
    const statRowsSub = document.getElementById('statRowsSub'); if (statRowsSub) statRowsSub.textContent = `Tháng ${thang}/${nam} · Khác biệt: ${c.soDongLech}`;

    renderTable(baseEl, data.baseline.rows, {
      labels: { MaHLV: 'Mã huấn luyện viên', MaCN: 'Chi nhánh trên lịch hẹn', SoBuoi: 'Số buổi' },
      empty: 'Không có dòng.'
    });
    renderTable(optEl, data.optimized.rows, {
      labels: { MaHLV: 'Mã huấn luyện viên', MaCN: 'Chi nhánh trong ngày tập', SoBuoi: 'Số buổi' },
      empty: 'Không có dòng.'
    });
    if (transferEl) {
      renderTable(transferEl, (data.transfers || []).map(r => ({
        MaNV: r.MaNV,
        HoTen: r.HoTen,
        MaCNCu: r.MaCNCu,
        MaCNMoi: r.MaCNMoi,
        NgayApDung: fmtDate(r.NgayApDung),
      })), {
        labels: { MaNV: 'Mã NV', HoTen: 'Huấn luyện viên', MaCNCu: 'Chi nhánh cũ', MaCNMoi: 'Chi nhánh mới', NgayApDung: 'Ngày áp dụng' },
        empty: 'Không có điều chuyển trong khoảng ngày đã chọn.'
      });
    }
    if (hoaHongEl) {
      renderTable(hoaHongEl, data.hoaHong.rows, {
        labels: { MaHLV: 'Mã huấn luyện viên', MaCN: 'Chi nhánh', SoBuoi: 'Số buổi' },
        empty: 'Kỳ này chưa có kết quả HoaHongPT.'
      });
    }

    const measured = data.measured && data.measured.baseline && data.measured.optimized ? data.measured : null;
    let benchmarkRows = [];
    if (measured) {
      benchmarkRows = [
        ...measured.baseline.elapsedMs.map((elapsedMs, i) => ({
          label: `Theo lịch hẹn - ${i + 1}`,
          elapsedMs,
          cpuMs: measured.baseline.cpuMs[i],
          logicalReads: measured.baseline.logicalReads[i],
          physicalReads: measured.baseline.physicalReads[i],
          rows: measured.baseline.rows[i],
        })),
        ...measured.optimized.elapsedMs.map((elapsedMs, i) => ({
          label: `Theo ngày làm việc - ${i + 1}`,
          elapsedMs,
          cpuMs: measured.optimized.cpuMs[i],
          logicalReads: measured.optimized.logicalReads[i],
          physicalReads: measured.optimized.physicalReads[i],
          rows: measured.optimized.rows[i],
        })),
      ];
    }
    document.getElementById('kt06Benchmark').innerHTML = benchmarkRows.length
      ? benchmarkRows.map((r, i) =>
          `<tr${i >= 3 ? ' class="good"' : ''}><td>${esc(r.label)}</td><td>${esc(r.elapsedMs)}</td><td>${esc(r.cpuMs)}</td><td>${esc(r.logicalReads)}</td><td>${esc(r.physicalReads)}</td><td>${esc(r.rows)}</td></tr>`
        ).join('')
      : `<tr><td colspan="6" class="muted">${esc(data.measured?.note || 'Chưa có số liệu đo IO/TIME.')}</td></tr>`;

    const rows = [
      { muc: 'Nhóm kết quả theo lịch hẹn', giaTri: data.baseline.rowCount },
      { muc: 'Nhóm kết quả theo ngày làm việc', giaTri: data.optimized.rowCount },
      { muc: 'Dòng hoa hồng đã lưu', giaTri: data.hoaHong.rowCount },
      { muc: 'Dòng khác với hoa hồng đã lưu', giaTri: c.soDongLech },
      { muc: 'Nhóm khác nhau giữa hai cách tính', giaTri: differentGroups },
    ];
    if (measured) {
      const readsImprovement = (
        measured.baseline.logicalReads[0] /
        measured.optimized.logicalReads[0]
      ).toFixed(1);
      rows.push(
        { muc: 'Số lượt đọc dữ liệu theo lịch hẹn', giaTri: measured.baseline.logicalReads.join(' / ') },
        { muc: 'Số lượt đọc dữ liệu theo ngày làm việc', giaTri: `${measured.optimized.logicalReads.join(' / ')} (khoảng ${readsImprovement} lần ít hơn)` },
      );
    }
    renderTable(cmpEl, rows, { labels: { muc: 'Thông tin', giaTri: 'Kết quả' } });
  } catch (err) {
    showM1Error(el, err);
  } finally {
    setBusy(btn, false);
  }
}

async function handleKT06(e) {
  e.preventDefault();
  const p = formDataObj(e.target);
  await runKT06(p.tu, p.den, p.thang, p.nam);
}

// Modal for plan images
function openModal(src, caption) {
  const modal = document.getElementById('imgModal');
  document.getElementById('modalImg').src = src;
  document.getElementById('modalCaption').textContent = caption || '';
  modal.classList.add('open');
  modal.setAttribute('aria-hidden', 'false');
}
function closeModal() {
  const modal = document.getElementById('imgModal');
  modal.classList.remove('open');
  modal.setAttribute('aria-hidden', 'true');
  document.getElementById('modalImg').src = '';
}

function wire() {
  document.getElementById('btnRefreshMeta')?.addEventListener('click', () => { /* health handled by shell */ loadMetaM1(); });
  document.getElementById('formLookup')?.addEventListener('submit', handleLookup);
  document.getElementById('formTransfer')?.addEventListener('submit', handleTransfer);
  document.getElementById('formAddRate')?.addEventListener('submit', handleAddRate);
  document.getElementById('btnRateUpdate')?.addEventListener('click', handleRateUpdate);
  document.getElementById('btnRateDelete')?.addEventListener('click', handleRateDelete);
  document.getElementById('btnTinh')?.addEventListener('click', handleTinhKy);
  document.getElementById('btnXemKy')?.addEventListener('click', handleXemKy);
  document.getElementById('btnChot')?.addEventListener('click', handleChotKy);
  document.getElementById('btnXoaKy')?.addEventListener('click', handleXoaKy);
  document.getElementById('formKT06')?.addEventListener('submit', handleKT06);

  function syncKT06PeriodFromMonth() {
    const f = document.getElementById('formKT06');
    const thang = Number(f.thang.value);
    const nam = Number(f.nam.value);
    if (!thang || thang < 1 || thang > 12 || !nam) return;
    const start = `${String(nam).padStart(4, '0')}-${String(thang).padStart(2, '0')}-01`;
    const endDate = new Date(`${start}T00:00:00Z`);
    endDate.setUTCMonth(endDate.getUTCMonth() + 1);
    f.tu.value = start;
    f.den.value = endDate.toISOString().slice(0, 10);
  }
  document.querySelector('#formKT06 [name="thang"]')?.addEventListener('change', syncKT06PeriodFromMonth);
  document.querySelector('#formKT06 [name="nam"]')?.addEventListener('change', syncKT06PeriodFromMonth);

  // presets
  document.getElementById('presetLookupBefore')?.addEventListener('click', () => {
    document.getElementById('lookupMaNV').value = 1; document.getElementById('lookupNgay').value = '2026-06-15';
    runLookup(1, '2026-06-15');
  });
  document.getElementById('presetLookupAfter')?.addEventListener('click', () => {
    document.getElementById('lookupMaNV').value = 1; document.getElementById('lookupNgay').value = '2026-07-15';
    runLookup(1, '2026-07-15');
  });
  document.getElementById('presetTransferValid')?.addEventListener('click', () => {
    document.getElementById('transferMaNV').value = 61; document.getElementById('transferMaCNMoi').value = 2; document.getElementById('transferNgay').value = '2026-06-01';
    showMsg(document.getElementById('transferResult'), 'Đã điền ví dụ chuyển nhân viên số 61 sang chi nhánh 2 từ ngày 01/06/2026. Bấm "Lưu thay đổi" để tiếp tục.', 'info');
  });
  document.getElementById('presetTransferInvalid')?.addEventListener('click', () => {
    document.getElementById('transferMaNV').value = 61; document.getElementById('transferMaCNMoi').value = 2; document.getElementById('transferNgay').value = '2025-01-01';
    showMsg(document.getElementById('transferResult'), 'Ví dụ này không thể lưu vì ngày bắt đầu không hợp lệ. Bấm "Lưu thay đổi" để xem thông báo.', 'info');
  });
  document.querySelectorAll('[data-kt06-preset]').forEach((button) => {
    button.addEventListener('click', () => {
      const thang = Number(button.dataset.thang);
      const nam = Number(button.dataset.nam || 2026);
      const f = document.getElementById('formKT06');
      const start = `${String(nam).padStart(4, '0')}-${String(thang).padStart(2, '0')}-01`;
      const endDate = new Date(`${start}T00:00:00Z`);
      endDate.setUTCMonth(endDate.getUTCMonth() + 1);
      f.tu.value = start;
      f.den.value = endDate.toISOString().slice(0, 10);
      f.thang.value = thang;
      f.nam.value = nam;
      runKT06(start, endDate.toISOString().slice(0, 10), thang, nam);
    });
  });

  // scenario buttons
  document.querySelectorAll('[data-action]').forEach(btn => {
    btn.addEventListener('click', async () => {
      const a = btn.dataset.action;
      if (a === 'health') { window.dispatchEvent(new CustomEvent('fitlife:refresh')); window.scrollTo({top:0,behavior:'smooth'}); }
      if (a === 'lookup-before') { location.hash = '#/tab/tra-cuu'; setTimeout(()=>document.getElementById('presetLookupBefore')?.click(), 50); }
      if (a === 'lookup-after') { location.hash = '#/tab/tra-cuu'; setTimeout(()=>document.getElementById('presetLookupAfter')?.click(), 50); }
      if (a === 'kt06') { location.hash = '#/tab/doi-soat'; setTimeout(()=>document.getElementById('btnPresetKT06')?.click(), 50); }
      if (a === 'view-ky') { location.hash = '#/tab/hoa-hong-ky'; setTimeout(async ()=>{ document.getElementById('kyThang').value = 6; document.getElementById('kyNam').value = 2026; await handleXemKy(); }, 60); }
      if (a === 'rate-block') { location.hash = '#/tab/muc-hoa-hong'; setTimeout(()=>handleRateUpdate(), 60); }
      if (a === 'delete-ky') { location.hash = '#/tab/hoa-hong-ky'; setTimeout(async ()=>{ document.getElementById('kyThang').value = 6; document.getElementById('kyNam').value = 2026; await handleXoaKy(); }, 60); }
      if (a === 'lock-ky') { location.hash = '#/tab/hoa-hong-ky'; setTimeout(async ()=>{ document.getElementById('kyThang').value = 6; document.getElementById('kyNam').value = 2026; await handleChotKy(); }, 60); }
    });
  });

  // image modal
  function captionFor(src) {
    if (src.includes('baseline')) return 'Sơ đồ tham khảo từ dữ liệu cũ; không phải kết quả của lần so sánh hiện tại.';
    if (src.includes('optim')) return 'Sơ đồ tham khảo từ dữ liệu cũ; không phải kết quả của lần so sánh hiện tại.';
    return src;
  }
  document.querySelectorAll('.zoomable').forEach(img => {
    img.addEventListener('click', () => openModal(img.dataset.plan || img.src, captionFor(img.src)));
  });
  const btnOpenPlan = document.getElementById('btnOpenPlan');
  if (btnOpenPlan) btnOpenPlan.addEventListener('click', (e) => { openModal(e.currentTarget.dataset.plan, captionFor(e.currentTarget.dataset.plan)); });
  document.getElementById('modalClose')?.addEventListener('click', closeModal);
  document.getElementById('imgModal')?.addEventListener('click', (e) => { if (e.target.id === 'imgModal') closeModal(); });
  document.addEventListener('keydown', (e) => { if (e.key === 'Escape') closeModal(); });
}

  const TAB_GROUP = {
    'tra-cuu': 'nhan-su',
    'dieu-chuyen': 'nhan-su',
    'muc-hoa-hong': 'nhan-su',
    'hoa-hong-ky': 'nhan-su',
    'doi-soat': 'nhan-su',
    'm2-lich-su-hang': 'hoi-vien',
    'm2-lich-su-diem': 'hoi-vien',
    'm2-kiem-tra-cong': 'hoi-vien',
    'm3-checkin-out': 'checkin-pt',
    'm3-dat-lich-pt': 'checkin-pt',
    'm3-huy-doi-lich': 'checkin-pt',
    'm3-hoan-thanh-danh-gia': 'checkin-pt',
    'm4-lap-hoa-don': 'hoa-don-bao-cao',
    'm4-bao-cao-doanh-thu': 'hoa-don-bao-cao',
    'm4-bao-cao-lap-day': 'hoa-don-bao-cao',
  };

  function showGroup(group) {
    const g = group || 'nhan-su';
    document.querySelectorAll('[data-home-group]').forEach(btn => {
      const active = btn.dataset.homeGroup === g;
      btn.classList.toggle('active', active);
      btn.setAttribute('aria-selected', active ? 'true' : 'false');
    });
    document.querySelectorAll('[data-home-group-panel]').forEach(p => p.classList.toggle('hidden', p.dataset.homeGroupPanel !== g));
  }

  function showTab(tab) {
    const key = TAB_GROUP[tab] ? tab : 'tra-cuu';
    const group = TAB_GROUP[key] || 'nhan-su';
    showGroup(group);

    // active state only for cards in visible group
    document.querySelectorAll('[data-home-tab]').forEach(btn => {
      const active = btn.dataset.homeTab === key;
      btn.classList.toggle('active', active);
      btn.setAttribute('aria-pressed', active ? 'true' : 'false');
    });
    document.querySelectorAll('[data-tab-panel]').forEach(p => p.classList.toggle('hidden', p.dataset.tabPanel !== key));

    // M1 lazy loads only
    if (key === 'doi-soat' && !showTab._kt06) { showTab._kt06 = true; runKT06('2026-06-01','2026-07-01',6,2026); }
    if (key === 'hoa-hong-ky' && !showTab._ky) { showTab._ky = true; handleXemKy(); }
    if (key === 'tra-cuu' && !showTab._lookup) { showTab._lookup = true; runLookup(1,'2026-06-15'); }
  }

  wire();
  loadMetaM1();

  // group tabs
  document.querySelectorAll('[data-home-group]').forEach(btn => btn.addEventListener('click', () => {
    const group = btn.dataset.homeGroup;
    const first = document.querySelector(`[data-home-group-panel="${group}"] [data-home-tab]`);
    const tab = first?.dataset.homeTab || 'tra-cuu';
    const next = `#/tab/${tab}`;
    if (location.hash === next) showTab(tab);
    else location.hash = next;
  }));

  document.querySelectorAll('[data-home-tab]').forEach(btn => btn.addEventListener('click', () => {
    const next = `#/tab/${btn.dataset.homeTab}`;
    if (location.hash === next) showTab(btn.dataset.homeTab);
    else location.hash = next;
  }));
  window.addEventListener('fitlife:home', (e) => showTab(e.detail?.tab || 'tra-cuu'));
  window.addEventListener('fitlife:refresh', () => loadMetaM1());
  // initial route handled by shell -> fitlife:home
}
