const { test, before, after, beforeEach } = require('node:test');
const assert = require('node:assert/strict');
const express = require('express');

let queries = [];
let handler = () => ({ recordset: [] });
let server;
let base;

// Stub getPool() trước khi require router để test chạy độc lập với SQL Server.
const dbPath = require.resolve('../db');
require.cache[dbPath] = {
  id: dbPath,
  filename: dbPath,
  loaded: true,
  exports: {
    sql: require('mssql'),
    getPool: async () => ({
      request: () => {
        const inputs = {};
        const req = {
          input(name, _type, value) {
            inputs[name] = value;
            return req;
          },
          async query(text) {
            queries.push({ text, inputs });
            return handler(text, inputs);
          },
        };
        return req;
      },
    }),
  },
};

const module2Routes = require('../routes/module2');

before(async () => {
  const app = express();
  app.use(express.json());
  app.use('/api/m2', module2Routes());
  await new Promise((resolve) => {
    server = app.listen(0, resolve);
  });
  base = `http://127.0.0.1:${server.address().port}/api/m2`;
});

after(async () => {
  await new Promise((resolve) => server.close(resolve));
});

beforeEach(() => {
  queries = [];
  handler = () => ({ recordset: [] });
});

async function call(path, options) {
  const res = await fetch(`${base}${path}`, options);
  return { status: res.status, body: await res.json() };
}

const MEMBER = { MaHV: 1, HoTenHV: 'HV Test' };

function historyHandler(count, rows) {
  return (text) => {
    if (/FROM dbo\.HoiVien/.test(text)) return { recordset: [MEMBER] };
    if (/COUNT\(\*\)/.test(text)) return { recordset: [{ TongSoDong: count }] };
    return { recordset: rows };
  };
}

test('removed DM-01/DM-03 endpoints return 501', async () => {
  const removed = [
    ['GET', '/danh-muc'],
    ['POST', '/dang-ky-mua-goi'],
    ['GET', '/hoa-don-chua-ghi-diem'],
    ['POST', '/ghi-diem-xet-hang'],
  ];
  for (const [method, path] of removed) {
    const { status, body } = await call(path, { method });
    assert.equal(status, 501, `${method} ${path} must be removed`);
    assert.equal(body.ok, false);
  }
});

test('GET /lich-su-hang rejects invalid maHV, thuTu, date range and limit', async () => {
  for (const qs of [
    'maHV=0',
    'maHV=abc',
    'maHV=1&thuTu=sideways',
    'maHV=1&tuNgay=2026-06-01&denNgay=2026-05-01',
    'maHV=1&limit=0',
    'maHV=1&limit=501',
  ]) {
    const { status, body } = await call(`/lich-su-hang?${qs}`);
    assert.equal(status, 400, qs);
    assert.equal(body.ok, false, qs);
  }
  assert.equal(queries.length, 0, 'validation must happen before querying DB');
});

test('GET /lich-su-hang returns rank history sorted desc with expected columns', async () => {
  const row = {
    ThoiDiemHieuLuc: '2026-06-01 00:00:01.000',
    MaHang: 2,
    TenHang: 'Gold',
    DiemToiThieu: 100,
    TyLeGiamGia: 0.05,
  };
  handler = historyHandler(1, [row]);

  const { status, body } = await call('/lich-su-hang?maHV=1');
  assert.equal(status, 200);
  assert.equal(body.ok, true);
  assert.equal(body.maHV, 1);
  assert.equal(body.hoTenHV, 'HV Test');
  assert.equal(body.tongSoDong, 1);
  assert.deepEqual(body.rows, [row]);

  const rowQuery = queries.find((q) => /FROM dbo\.LichSuHang/.test(q.text) && /TOP \(@Limit\)/.test(q.text));
  assert.ok(rowQuery, 'must query dbo.LichSuHang');
  assert.match(rowQuery.text, /TOP \(@Limit\)/);
  assert.match(rowQuery.text, /ORDER BY l\.ThoiDiemHieuLuc DESC/);
  assert.equal(rowQuery.inputs.MaHV, 1);
  assert.equal(rowQuery.inputs.Limit, 100);
});

test('GET /lich-su-hang supports asc sort and inclusive date filters', async () => {
  handler = historyHandler(0, []);
  const { status } = await call(
    '/lich-su-hang?maHV=1&thuTu=asc&tuNgay=2026-01-01&denNgay=2026-12-31&limit=25',
  );
  assert.equal(status, 200);
  const rowQuery = queries.find((q) => /FROM dbo\.LichSuHang/.test(q.text) && /TOP \(@Limit\)/.test(q.text));
  assert.match(rowQuery.text, /ORDER BY l\.ThoiDiemHieuLuc ASC/);
  assert.match(rowQuery.text, /l\.ThoiDiemHieuLuc >= @TuNgay/);
  assert.match(rowQuery.text, /l\.ThoiDiemHieuLuc < DATEADD\(DAY, 1, @DenNgay\)/);
  assert.equal(rowQuery.inputs.Limit, 25);
  assert.equal(rowQuery.inputs.TuNgay, '2026-01-01');
  assert.equal(rowQuery.inputs.DenNgay, '2026-12-31');
});

test('GET /lich-su-diem returns point history sorted desc with expected columns', async () => {
  const row = {
    MaHD: 90001,
    NgayLap: '2026-06-01',
    ThoiDiem: '2026-06-01 00:00:01',
    SoDiem: 9,
    TrangThaiXet: 'Còn hạn',
  };
  handler = historyHandler(1, [row]);

  const { status, body } = await call('/lich-su-diem?maHV=1');
  assert.equal(status, 200);
  assert.equal(body.ok, true);
  assert.equal(body.tongSoDong, 1);
  assert.deepEqual(body.rows, [row]);

  const rowQuery = queries.find((q) => /FROM dbo\.LichSuDiem/.test(q.text) && /TOP \(@Limit\)/.test(q.text));
  assert.ok(rowQuery, 'must query dbo.LichSuDiem');
  assert.match(rowQuery.text, /TOP \(@Limit\)/);
  assert.match(rowQuery.text, /ORDER BY d\.ThoiDiem DESC, d\.MaHD DESC/);
  assert.match(rowQuery.text, /JOIN dbo\.HoaDon AS hd/);
});

test('history endpoints distinguish missing member from empty history', async () => {
  handler = () => ({ recordset: [] });
  const missing = await call('/lich-su-hang?maHV=999999');
  assert.equal(missing.status, 200);
  assert.equal(missing.body.ok, true);
  assert.equal(missing.body.hoTenHV, null);
  assert.deepEqual(missing.body.rows, []);
  assert.match(missing.body.message, /Không tìm thấy hội viên/);

  handler = historyHandler(0, []);
  const empty = await call('/lich-su-diem?maHV=1');
  assert.equal(empty.status, 200);
  assert.equal(empty.body.hoTenHV, 'HV Test');
  assert.equal(empty.body.tongSoDong, 0);
  assert.match(empty.body.message, /chưa có lịch sử cộng điểm/);
});

test('history endpoints report truncation when more rows exist', async () => {
  handler = historyHandler(250, [{ MaHD: 1, SoDiem: 5 }]);
  const { status, body } = await call('/lich-su-diem?maHV=1');
  assert.equal(status, 200);
  assert.equal(body.tongSoDong, 250);
  assert.equal(body.rows.length, 1);
  assert.match(body.message, /1\/250/);
});

test('/api/m2/_info advertises history endpoints and keeps gate check', async () => {
  const { status, body } = await call('/_info');
  assert.equal(status, 200);
  const paths = body.demoEndpoints.endpoints.map((e) => e.path);
  assert.ok(paths.includes('/api/m2/lich-su-hang'));
  assert.ok(paths.includes('/api/m2/lich-su-diem'));
  assert.ok(paths.includes('/api/m2/kiem-tra-quyen-vao-cong'));
  assert.ok(!paths.some((p) => p.includes('dang-ky-mua-goi') || p.includes('ghi-diem-xet-hang')));
});
