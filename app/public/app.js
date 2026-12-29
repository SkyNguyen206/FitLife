// LEGACY (không được load bởi index.html).
// Runtime hiện tại: /js/shell.js -> /js/module1.js (M1/V5 của Tài).
// File này giữ lại để tham chiếu cũ, KHÔNG đồng bộ thêm.


async function api(url, options = {}) {
  const res = await fetch(url, {
    headers: { 'Content-Type': 'application/json', ...(options.headers || {}) },
    ...options,
  });
  const data = await res.json().catch(() => ({ ok: false, error: `HTTP ${res.status}` }));
  if (!res.ok || data.ok === false) {
    const err = new Error(data.error || `HTTP ${res.status}`);
    err.data = data;
    throw err;
  }
  return data;
}

function esc(v) {
  return String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}
function showMsg(el, message, type = 'info') { el.innerHTML = `<div class="msg ${type}">${esc(message)}</div>`; }
function showErr(el, err) { showMsg(el, err?.data?.error || err?.message || String(err), 'err'); }
function setBusy(btn, busy, label) {
  if (!btn) return;
  if (!btn.dataset.label) btn.dataset.label = btn.textContent;
  btn.disabled = busy;
  btn.textContent = busy ? (label || 'Đang chạy...') : btn.dataset.label;
}

function formatCell(v) {
  if (v === null || v === undefined) return '<span class="muted">NULL</span>';
  if (typeof v === 'string' && /^\d{4}-\d{2}-\d{2}T/.test(v)) return esc(v.replace('T', ' ').replace(/\.\d+Z?$/, '').replace('Z', ''));
  if (typeof v === 'number') return esc(v.toLocaleString('vi-VN'));
  return esc(v);
}

function renderTable(el, rows, opts = {}) {
  if (!rows || rows.length === 0) { showMsg(el, opts.empty || 'Không có dữ liệu.', 'info'); return; }
  const cols = opts.columns || Object.keys(rows[0]);
  const thead = cols.map(c => `<th>${esc(opts.labels?.[c] || c)}</th>`).join('');
  const tbody = rows.map(r => {
    const cls = opts.rowClass ? opts.rowClass(r) : '';
    return `<tr class="${cls}">${cols.map(c => `<td>${formatCell(r[c])}</td>`).join('')}</tr>`;
  }).join('');
  el.innerHTML = `<div class="table-wrap"><table class="table"><thead><tr>${thead}</tr></thead><tbody>${tbody}</tbody></table></div>`;
}

function formDataObj(form) {
  const fd = new FormData(form); const o = {};
  for (const [k, v] of fd.entries()) o[k] = v;
  return o;
}
function kyFromForm() {
  return { thang: Number(document.getElementById('kyThang').value), nam: Number(document.getElementById('kyNam').value) };
}
function scrollToId(id) { const el = document.getElementById(id); if (el) el.scrollIntoView({ behavior: 'smooth', block: 'start' }); }

async function loadHealth() {
  const status = document.getElementById('healthStatus');
  const meta = document.getElementById('healthMeta');
  try {
    const data = await api('/api/health');
    status.className = 'badge ok';
    status.textContent = 'Kết nối OK';
    meta.innerHTML = `DB: <code>${esc(data.db.dbName)}</code> @ <code>${esc(data.config.server)}:${esc(data.config.port)}</code><br/>` +
      `Server time: ${esc(String(data.db.serverTime))}<br/>Booking table: <code>${esc(data.bookingTable)}</code>`;
    document.getElementById('bookingTableLabel').textContent = data.bookingTable;
    return data;
  } catch (err) {
    status.className = 'badge err';
    status.textContent = 'Lỗi kết nối';
    meta.textContent = err.message;
    throw err;
  }
}

async function loadMeta() {
  try {
    const data = await api('/api/meta');
    renderTable(document.getElementById('rateTable'), data.mucHoaHong, {
      labels: { NgayApDung: 'Ngày áp dụng', SoTien: 'Số tiền/buổi' },
      empty: 'Chưa có mức hoa hồng.',
    });
    if (data.mucHoaHong?.[0]?.NgayApDung) {
      document.getElementById('rateTestDate').value = String(data.mucHoaHong[0].NgayApDung).slice(0, 10);
    }
  } catch (err) {
    showErr(document.getElementById('rateTable'), err);
  }
}

// DM-08
async function runLookup(maNV, ngay) {
  const el = document.getElementById('lookupResult');
  showMsg(el, 'Đang tra cứu...');
  try {
    const data = await api(`/api/lich-su-cong-tac?maNV=${encodeURIComponent(maNV)}&ngay=${encodeURIComponent(ngay)}`);
    const maCN = data.maCNTaiNgay === null
      ? '<span class="muted">NULL (không có bản công tác chứa ngày này)</span>'
      : `<strong class="hl-inline">CN ${esc(data.maCNTaiNgay)}</strong>`;
    let html = `<div class="msg ok">MaNV <strong>${esc(data.maNV)}</strong> tại ngày <strong>${esc(data.ngay)}</strong> → MaCN công tác: ${maCN} <span class="muted">(fn_XacDinhChiNhanhTaiNgay)</span></div>`;
    html += `<div class="subhead">Lịch sử công tác</div>`;
    el.innerHTML = html;
    const tableDiv = document.createElement('div');
    el.appendChild(tableDiv);
    renderTable(tableDiv, data.lichSu, {
      labels: { MaNV: 'MaNV', HoTen: 'Họ tên', MaCN: 'MaCN', TenCN: 'Tên CN', NgayBatDau: 'Ngày bắt đầu', NgayKetThuc: 'Ngày kết thúc', TinhTrang: 'Tình trạng' },
      rowClass: (r) => {
        const d = String(data.ngay);
        const start = String(r.NgayBatDau).slice(0, 10);
        const end = r.NgayKetThuc ? String(r.NgayKetThuc).slice(0, 10) : '9999-12-31';
        return (d >= start && d <= end) ? 'hl' : '';
      },
      empty: 'NV này chưa có lịch sử công tác.',
    });
    return data;
  } catch (err) {
    showErr(el, err);
  }
}
async function handleLookup(e) {
  e.preventDefault();
  const { maNV, ngay } = formDataObj(e.target);
  await runLookup(maNV, ngay);
}

// DM-10
async function handleTransfer(e) {
  e.preventDefault();
  const el = document.getElementById('transferResult');
  const btn = e.submitter;
  setBusy(btn, true, 'Đang chạy...');
  showMsg(el, 'Đang thực hiện điều chuyển (sp_DieuChuyenNhanVien)...');
  const body = formDataObj(e.target);
  try {
    const data = await api('/api/dieu-chuyen', { method: 'POST', body: JSON.stringify(body) });
    let html = `<div class="msg ok">${esc(data.message)}</div><div class="subhead">5 bản ghi công tác gần nhất sau điều chuyển</div>`;
    el.innerHTML = html;
    const tableDiv = document.createElement('div');
    el.appendChild(tableDiv);
    renderTable(tableDiv, data.lichSuSau, {
      labels: { MaNV: 'MaNV', MaCN: 'MaCN', NgayBatDau: 'Ngày bắt đầu', NgayKetThuc: 'Ngày kết thúc' },
      rowClass: (r) => r.NgayKetThuc === null ? 'good' : '',
    });
  } catch (err) {
    showErr(el, err);
  } finally {
    setBusy(btn, false);
  }
}

// DM-09
async function handleAddRate(e) {
  e.preventDefault();
  const el = document.getElementById('rateResult');
  showMsg(el, 'Đang thêm mức hoa hồng...');
  try {
    const data = await api('/api/muc-hoa-hong', { method: 'POST', body: JSON.stringify(formDataObj(e.target)) });
    showMsg(el, data.message, 'ok');
    await loadMeta();
  } catch (err) { showErr(el, err); }
}
async function handleRateUpdate() {
  const el = document.getElementById('rateResult');
  showMsg(el, 'Đang thử UPDATE (kỳ vọng bị TRG_MucHoaHongPT_AppendOnly chặn)...');
  try {
    const data = await api('/api/muc-hoa-hong/demo-update', {
      method: 'POST',
      body: JSON.stringify({ ngayApDung: document.getElementById('rateTestDate').value, soTienMoi: document.getElementById('rateTestMoney').value })
    });
    showMsg(el, data.message, 'ok');
  } catch (err) { showErr(el, err); }
}
async function handleRateDelete() {
  const el = document.getElementById('rateResult');
  showMsg(el, 'Đang thử DELETE (kỳ vọng bị TRG_MucHoaHongPT_AppendOnly chặn)...');
  try {
    const data = await api('/api/muc-hoa-hong/demo-delete', {
      method: 'POST',
      body: JSON.stringify({ ngayApDung: document.getElementById('rateTestDate').value })
    });
    showMsg(el, data.message, 'ok');
  } catch (err) { showErr(el, err); }
}

// DM-12/13/11
async function handleTinhKy() {
  const el = document.getElementById('kyResult');
  const { thang, nam } = kyFromForm();
  const btn = document.getElementById('btnTinh');
  setBusy(btn, true);
  showMsg(el, `Đang tính hoa hồng kỳ ${thang}/${nam} (sp_TinhHoaHongPT)...`);
  try {
    const data = await api('/api/tinh-hoa-hong', { method: 'POST', body: JSON.stringify({ thang, nam }) });
    showMsg(el, data.message, 'ok');
    await handleXemKy();
  } catch (err) { showErr(el, err); }
  finally { setBusy(btn, false); }
}

async function handleXemKy() {
  const el = document.getElementById('kyResult');
  const summaryEl = document.getElementById('kySummary');
  const tableEl = document.getElementById('kyTable');
  const { thang, nam } = kyFromForm();
  showMsg(el, `Đang tải hoa hồng kỳ ${thang}/${nam}...`);
  try {
    const data = await api(`/api/hoa-hong?thang=${thang}&nam=${nam}`);
    const ky = data.ky;
    if (!ky) {
      showMsg(el, `Không tìm thấy kỳ ${thang}/${nam} trong KyHoaHong.`, 'err');
      summaryEl.innerHTML = ''; tableEl.innerHTML = '';
      return null;
    }
    const badge = ky.TrangThai === 'Đã chốt' ? '<span class="badge err">Đã chốt</span>' : '<span class="badge ok">Chưa chốt</span>';
    showMsg(el, `Kỳ ${ky.Thang}/${ky.Nam} — ${badge} — Ngày áp dụng mức: ${String(ky.NgayApDung).slice(0,10)}`, 'ok');
    // Replace innerHTML msg but keep badge html: render manually
    el.innerHTML = `<div class="msg ok">Kỳ <strong>${esc(ky.Thang)}/${esc(ky.Nam)}</strong> — Trạng thái: ${badge} — Ngày áp dụng mức: <code>${esc(String(ky.NgayApDung).slice(0,10))}</code></div>`;
    const s = data.summary || {};
    summaryEl.innerHTML = `<div class="kv">
      <div class="k">Số dòng HoaHongPT</div><div><strong>${esc(s.SoDong ?? 0)}</strong></div>
      <div class="k">Tổng số buổi</div><div><strong>${esc(Number(s.TongSoBuoi||0).toLocaleString('vi-VN'))}</strong></div>
      <div class="k">Tổng tiền hoa hồng</div><div><strong>${esc(Number(s.TongTien||0).toLocaleString('vi-VN'))}</strong></div>
    </div>`;
    renderTable(tableEl, data.rows, {
      labels: { MaNV: 'MaHLV', HoTen: 'Họ tên', MaCN: 'MaCN', TenCN: 'Tên CN', Thang: 'Tháng', Nam: 'Năm', SoBuoi: 'Số buổi', SoTienMotBuoi: 'Số tiền/buổi', TongHoaHong: 'Tổng hoa hồng' },
      rowClass: (r) => Number(r.MaNV) === 1 ? 'hl' : '',
      empty: 'Chưa có dòng hoa hồng cho kỳ này (hãy bấm "DM-12 Tính kỳ").',
    });
    return data;
  } catch (err) {
    showErr(el, err); summaryEl.innerHTML = ''; tableEl.innerHTML = '';
  }
}

async function handleChotKy() {
  const el = document.getElementById('kyResult');
  const { thang, nam } = kyFromForm();
  if (!confirm(`Chốt kỳ ${thang}/${nam}? Kỳ đã chốt sẽ bị TRG_KyHoaHong_KhoaKyChot khóa (không sửa/xóa/tính lại).`)) return;
  showMsg(el, `Đang chốt kỳ ${thang}/${nam} (sp_ChotKyHoaHong)...`);
  try {
    const data = await api('/api/chot-ky', { method: 'POST', body: JSON.stringify({ thang, nam }) });
    showMsg(el, data.message, 'ok');
    await handleXemKy();
  } catch (err) { showErr(el, err); }
}

async function handleXoaKy() {
  const el = document.getElementById('kyResult');
  const { thang, nam } = kyFromForm();
  if (!confirm(`Xóa HoaHongPT của kỳ ${thang}/${nam}? Chỉ thành công khi kỳ CHƯA chốt.`)) return;
  showMsg(el, `Đang xóa HoaHongPT kỳ ${thang}/${nam}...`);
  try {
    const data = await api(`/api/hoa-hong?thang=${thang}&nam=${nam}`, { method: 'DELETE' });
    showMsg(el, data.message, 'ok');
    await handleXemKy();
  } catch (err) { showErr(el, err); }
}

// DM-14
function buildSqlText(mode, table, tu, den) {
  if (mode === 'baseline') {
    return `-- Baseline (sai RB-21): gán theo lh.MaCN\nSELECT lh.MaHLV, lh.MaCN, COUNT(*) AS SoBuoi\nFROM dbo.${table} AS lh\nWHERE lh.TrangThai = N'Đã hoàn thành'\n  AND lh.ThoiGianBatDau >= '${tu}'\n  AND lh.ThoiGianBatDau <  '${den}'\nGROUP BY lh.MaHLV, lh.MaCN\nORDER BY lh.MaHLV, lh.MaCN;`;
  }
  return `-- Sau tối ưu (đúng RB-21): CN tại ngày dạy\nSELECT lh.MaHLV,\n       dbo.fn_XacDinhChiNhanhTaiNgay(lh.MaHLV, CAST(lh.ThoiGianBatDau AS DATE)) AS MaCN,\n       COUNT(*) AS SoBuoi\nFROM dbo.${table} AS lh\nWHERE lh.TrangThai = N'Đã hoàn thành'\n  AND lh.ThoiGianBatDau >= '${tu}'\n  AND lh.ThoiGianBatDau <  '${den}'\nGROUP BY lh.MaHLV,\n         dbo.fn_XacDinhChiNhanhTaiNgay(lh.MaHLV, CAST(lh.ThoiGianBatDau AS DATE))\nORDER BY lh.MaHLV, MaCN;`;
}

async function runKT06(tu, den, thang, nam) {
  const el = document.getElementById('kt06Result');
  const baseEl = document.getElementById('kt06Baseline');
  const optEl = document.getElementById('kt06Optimized');
  const cmpEl = document.getElementById('kt06Compare');
  const btn = document.getElementById('btnRunKT06');
  setBusy(btn, true, 'Đang chạy...');
  showMsg(el, 'Đang chạy KT-06 (baseline + tối ưu + đối soát HoaHongPT)...');
  baseEl.innerHTML = ''; optEl.innerHTML = ''; cmpEl.innerHTML = '';
  try {
    const data = await api(`/api/kt06/compare?tu=${encodeURIComponent(tu)}&den=${encodeURIComponent(den)}&thang=${encodeURIComponent(thang)}&nam=${encodeURIComponent(nam)}`);
    const c = data.compare;
    document.getElementById('sqlBaseline').textContent = buildSqlText('baseline', data.bookingTable, tu, den);
    document.getElementById('sqlOptimized').textContent = buildSqlText('optimized', data.bookingTable, tu, den);

    const ok = c.soDongLech === 0;
    const sameAsBad = c.baselineVsOptimized.onlyInA.length === 0 && c.baselineVsOptimized.onlyInB.length === 0;
    el.innerHTML = `<div class="msg ${ok ? 'ok' : 'err'}">
      <strong>Kết luận:</strong> Đã đối soát toàn bộ huấn luyện viên trong khoảng ngày đã chọn.<br/>
      Hai cách tính: ${sameAsBad ? '<span class="good-text">không khác nhau</span>' : '<span class="bad-text">có nhóm khác nhau</span>'}.<br/>
      SoDongLech (tối ưu vs HoaHongPT kỳ ${esc(thang)}/${esc(nam)}) = <strong>${esc(c.soDongLech)}</strong> ${ok ? '✓' : '✗'}.
      <span class="muted">(Bảng nguồn: ${esc(data.bookingTable)}, ${esc(data.baseline.rowCount)} dòng)</span>
    </div>`;

    renderTable(baseEl, data.baseline.rows, {
      labels: { MaHLV: 'MaHLV', MaCN: 'MaCN (lịch hẹn)', SoBuoi: 'Số buổi' },
      rowClass: (r) => Number(r.MaHLV) === 1 ? 'hl-bad' : '',
      empty: 'Không có dòng.'
    });
    renderTable(optEl, data.optimized.rows, {
      labels: { MaHLV: 'MaHLV', MaCN: 'MaCN (tại ngày dạy)', SoBuoi: 'Số buổi' },
      rowClass: (r) => Number(r.MaHLV) === 1 ? 'good' : '',
      empty: 'Không có dòng.'
    });

    const rows = [
      { muc: 'Baseline rows', giaTri: data.baseline.rowCount },
      { muc: 'Optimized rows', giaTri: data.optimized.rowCount },
      { muc: 'HoaHongPT rows (kỳ)', giaTri: data.hoaHong.rowCount },
      { muc: 'SoDongLech (optimized vs HoaHongPT)', giaTri: c.soDongLech },
      { muc: 'Baseline khác Optimized (chỉ ở baseline)', giaTri: c.baselineVsOptimized.onlyInA.join('; ') || '(không)' },
      { muc: 'Baseline khác Optimized (chỉ ở optimized)', giaTri: c.baselineVsOptimized.onlyInB.join('; ') || '(không)' },
      { muc: 'Logical reads (baseline, 3 lần)', giaTri: '590 / 590 / 590' },
      { muc: 'Logical reads (optimized, 3 lần)', giaTri: '17 / 17 / 17 (~35x ít hơn)' },
    ];
    renderTable(cmpEl, rows, { labels: { muc: 'Mục', giaTri: 'Giá trị' } });
  } catch (err) {
    showErr(el, err);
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
  document.getElementById('btnRefreshMeta').addEventListener('click', () => { loadHealth(); loadMeta(); });
  document.getElementById('formLookup').addEventListener('submit', handleLookup);
  document.getElementById('formTransfer').addEventListener('submit', handleTransfer);
  document.getElementById('formAddRate').addEventListener('submit', handleAddRate);
  document.getElementById('btnRateUpdate').addEventListener('click', handleRateUpdate);
  document.getElementById('btnRateDelete').addEventListener('click', handleRateDelete);
  document.getElementById('btnTinh').addEventListener('click', handleTinhKy);
  document.getElementById('btnXemKy').addEventListener('click', handleXemKy);
  document.getElementById('btnChot').addEventListener('click', handleChotKy);
  document.getElementById('btnXoaKy').addEventListener('click', handleXoaKy);
  document.getElementById('formKT06').addEventListener('submit', handleKT06);

  // presets
  document.getElementById('presetLookupBefore').addEventListener('click', () => {
    document.getElementById('lookupMaNV').value = 1; document.getElementById('lookupNgay').value = '2026-06-15';
    runLookup(1, '2026-06-15'); scrollToId('sec-congtac');
  });
  document.getElementById('presetLookupAfter').addEventListener('click', () => {
    document.getElementById('lookupMaNV').value = 1; document.getElementById('lookupNgay').value = '2026-07-15';
    runLookup(1, '2026-07-15'); scrollToId('sec-congtac');
  });
  document.getElementById('presetTransferValid').addEventListener('click', () => {
    document.getElementById('transferMaNV').value = 2; document.getElementById('transferMaCNMoi').value = 2; document.getElementById('transferNgay').value = '2026-08-01';
    showMsg(document.getElementById('transferResult'), 'Đã nạp preset hợp lệ (NV 2 → CN 2, 2026-08-01). Bấm "Điều chuyển" để chạy. Lưu ý: nếu đã chạy trước đó thì SP có thể báo trạng thái hiện tại.', 'info');
  });
  document.getElementById('presetTransferInvalid').addEventListener('click', () => {
    document.getElementById('transferMaNV').value = 1; document.getElementById('transferMaCNMoi').value = 2; document.getElementById('transferNgay').value = '2026-08-01';
    showMsg(document.getElementById('transferResult'), 'Đã nạp preset lỗi (NV 1 đang ở CN 2). Bấm "Điều chuyển" để thấy lỗi RB từ SP.', 'info');
  });
  document.getElementById('btnPresetKT06').addEventListener('click', () => {
    const f = document.getElementById('formKT06');
    f.tu.value = '2026-06-01'; f.den.value = '2026-07-01'; f.thang.value = 6; f.nam.value = 2026;
    runKT06('2026-06-01', '2026-07-01', 6, 2026);
  });

  // scenario buttons
  document.querySelectorAll('[data-action]').forEach(btn => {
    btn.addEventListener('click', async () => {
      const a = btn.dataset.action;
      if (a === 'health') { scrollToId('healthBox'); await loadHealth(); }
      if (a === 'lookup-before') { scrollToId('sec-congtac'); document.getElementById('presetLookupBefore').click(); }
      if (a === 'lookup-after') { scrollToId('sec-congtac'); document.getElementById('presetLookupAfter').click(); }
      if (a === 'kt06') { scrollToId('sec-kt06'); document.getElementById('btnPresetKT06').click(); }
      if (a === 'view-ky') { scrollToId('sec-hoahong'); document.getElementById('kyThang').value = 6; document.getElementById('kyNam').value = 2026; await handleXemKy(); }
      if (a === 'rate-block') { scrollToId('sec-hoahong'); await handleRateUpdate(); }
      if (a === 'delete-ky') { scrollToId('sec-hoahong'); document.getElementById('kyThang').value = 6; document.getElementById('kyNam').value = 2026; await handleXoaKy(); }
      if (a === 'lock-ky') { scrollToId('sec-hoahong'); document.getElementById('kyThang').value = 6; document.getElementById('kyNam').value = 2026; await handleChotKy(); }
    });
  });

  // image modal
  function captionFor(src) {
    if (src.includes('baseline')) return 'Actual Execution Plan — Baseline KT-06 (Clustered Index Scan, logical reads 590).';
    if (src.includes('optim')) return 'Actual Execution Plan — Sau tối ưu KT-06 (filtered index + LichSuCongTac, logical reads 17).';
    return src;
  }
  document.querySelectorAll('.zoomable').forEach(img => {
    img.addEventListener('click', () => openModal(img.dataset.plan || img.src, captionFor(img.src)));
  });
  document.getElementById('btnOpenPlan').addEventListener('click', (e) => {
    const src = e.currentTarget.dataset.plan;
    openModal(src, captionFor(src));
  });
  document.getElementById('modalClose').addEventListener('click', closeModal);
  document.getElementById('imgModal').addEventListener('click', (e) => { if (e.target.id === 'imgModal') closeModal(); });
  document.addEventListener('keydown', (e) => { if (e.key === 'Escape') closeModal(); });
}

wire();
loadHealth();
loadMeta();
// default demo state
runLookup(1, '2026-06-15');
handleXemKy();
runKT06('2026-06-01', '2026-07-01', 6, 2026);
