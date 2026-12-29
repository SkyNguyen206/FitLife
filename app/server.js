const path = require('path');
const express = require('express');
const { sql, getPool, config } = require('./db');
require('dotenv').config();

const module1Routes = require('./routes/module1');
const module2Routes = require('./routes/module2');
const module3Routes = require('./routes/module3');
const module4Routes = require('./routes/module4');
const memberPortalRoutes = require('./routes/memberPortal');
const entityRoutes = require('./routes/entities');

const app = express();
const PORT = parseInt(process.env.PORT || '3000', 10);

const ALLOWED_BOOKING_TABLES = new Set(['LichHenPT']);
const BOOKING_TABLE = ALLOWED_BOOKING_TABLES.has(process.env.BOOKING_TABLE)
  ? process.env.BOOKING_TABLE
  : 'LichHenPT';

app.use(express.json());
app.use(express.static(path.join(__dirname, 'public')));

app.get('/api/health', async (_req, res) => {
  try {
    const pool = await getPool();
    const r = await pool.request().query('SELECT DB_NAME() AS dbName, @@SERVERNAME AS serverName, SYSDATETIME() AS serverTime;');
    res.json({
      ok: true,
      db: r.recordset[0],
      bookingTable: BOOKING_TABLE,
      config: { server: config.server, port: config.port, database: config.database, user: config.user },
    });
  } catch (err) {
    const message = err?.originalError?.info?.message || err?.message || String(err);
    res.status(500).json({ ok: false, error: message });
  }
});

app.get('/api/meta', async (_req, res) => {
  try {
    const pool = await getPool();
    const [nv, cn, ky, muc] = await Promise.all([
      pool.request().query("SELECT TOP 200 MaNV, HoTen FROM dbo.NhanVien ORDER BY MaNV;"),
      pool.request().query("SELECT MaCN, TenCN, TrangThai FROM dbo.ChiNhanh ORDER BY MaCN;"),
      pool.request().query("SELECT Thang, Nam, TrangThai, NgayApDung FROM dbo.KyHoaHong ORDER BY Nam, Thang;"),
      pool.request().query("SELECT NgayApDung, SoTien FROM dbo.MucHoaHongPT ORDER BY NgayApDung DESC;"),
    ]);
    res.json({ ok: true, nhanVien: nv.recordset, chiNhanh: cn.recordset, kyHoaHong: ky.recordset, mucHoaHong: muc.recordset, bookingTable: BOOKING_TABLE });
  } catch (err) {
    const message = err?.originalError?.info?.message || err?.message || String(err);
    res.status(500).json({ ok: false, error: message });
  }
});

// API (mỗi module có route riêng để tránh đụng phần nhau)
app.use('/api/m1', module1Routes({ getBookingTable: () => BOOKING_TABLE }));
app.use('/api/m2', module2Routes());
app.use('/api/m3', module3Routes());
app.use('/api/m4', module4Routes());
app.use('/api/member-portal', memberPortalRoutes());
// Backward-compatible aliases (M1 cũ)
app.use('/api', module1Routes({ getBookingTable: () => BOOKING_TABLE }));
app.use('/api/entities', entityRoutes());

app.get('*', (_req, res) => {
  res.sendFile(path.join(__dirname, 'public', 'index.html'));
});

app.listen(PORT, () => {
  console.log(`FitLife demo listening on http://localhost:${PORT}`);
  console.log(`[config] DB=${config.server}:${config.port}/${config.database} user=${config.user} bookingTable=${BOOKING_TABLE}`);
});
