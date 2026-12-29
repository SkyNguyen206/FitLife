const express = require('express');
const { sql, getPool, sendErr, asInt, asDateStr } = require('./_utils');

/**
 * WORKPLACE: app/routes/module2.js
 * Phân công: xem docs/Phan_cong_GĐ2.md (M2 - Hội viên & Loyalty)
 * DM-04 (KB-04, KT-01 phần cổng): Kiểm tra quyền vào cổng (Tìm kiếm)
 * Tra cứu lịch sử hạng / lịch sử cộng điểm theo MaHV
 *
 * Đăng ký hội viên, mua gói đầu tiên và cộng điểm/xét hạng đã đi kèm luồng
 * lập hóa đơn dbo.usp_ThanhToan_HoaDon (M4); hạ hạng do dbo.usp_Job_HetHanDiem
 * (job 00:10) xử lý. M2 không còn endpoint ghi tay nào.
 */
module.exports = function module2Routes() {
  const router = express.Router();

  router.get('/_info', (_req, res) => {
    res.json({
      ok: true,
      module: 'M2',
      scope: 'Hội viên & Loyalty',
      kbs: ['KB-04'],
      dms: ['DM-04', 'Tra cứu lịch sử hạng', 'Tra cứu lịch sử cộng điểm'],
      kts: ['KT-01 (phần cổng)'],
      workplace: {
        route: 'app/routes/module2.js',
        ui: 'app/public/js/module2.js',
        sql: [
          'scripts/02_programmability/00_functions.sql',
          'scripts/01_schema/01_tables.sql',
        ],
      },
      databaseObjects: {
        functions: ['fn_CoGoiHieuLuc'],
        tables: ['HoiVien', 'GoiDaMua', 'GoiDichVu', 'LichSuHang', 'HangThanhVien', 'LichSuDiem', 'HoaDon'],
      },
      demoEndpoints: {
        routeFile: 'app/routes/module2.js',
        endpoints: [
          { method: 'GET', path: '/api/m2/kiem-tra-quyen-vao-cong', fn: 'fn_CoGoiHieuLuc' },
          { method: 'GET', path: '/api/m2/lich-su-hang', note: 'Lịch sử thay đổi hạng theo MaHV (LichSuHang)' },
          { method: 'GET', path: '/api/m2/lich-su-diem', note: 'Lịch sử cộng điểm theo MaHV (LichSuDiem)' },
        ],
      },
      note: 'DM-01/DM-03 được xử lý trong dbo.usp_ThanhToan_HoaDon (M4) và dbo.usp_Job_HetHanDiem; DM-04 dùng fn_CoGoiHieuLuc.',
    });
  });

  // Tham số chung cho 2 API lịch sử:
  // maHV (bắt buộc), tuNgay?/denNgay? (YYYY-MM-DD, lọc bao gồm cả hai đầu),
  // thuTu? ('desc' mặc định | 'asc'), limit? (1..500, mặc định 100).
  function parseHistoryParams(req) {
    const maHV = asInt(req.query.maHV, 'maHV');
    if (maHV < 1) throw new Error('maHV phải là số nguyên dương.');
    const tuNgay = req.query.tuNgay ? asDateStr(req.query.tuNgay, 'tuNgay') : null;
    const denNgay = req.query.denNgay ? asDateStr(req.query.denNgay, 'denNgay') : null;
    if (tuNgay && denNgay && tuNgay > denNgay) {
      throw new Error('tuNgay phải nhỏ hơn hoặc bằng denNgay.');
    }
    const thuTu = req.query.thuTu === undefined ? 'desc' : req.query.thuTu;
    if (thuTu !== 'asc' && thuTu !== 'desc') {
      throw new Error('thuTu phải là asc hoặc desc.');
    }
    const limit = req.query.limit === undefined ? 100 : asInt(req.query.limit, 'limit');
    if (limit < 1 || limit > 500) throw new Error('limit phải nằm trong khoảng 1..500.');
    return { maHV, tuNgay, denNgay, direction: thuTu.toUpperCase(), limit };
  }

  const HISTORY_HANG = {
    table: 'dbo.LichSuHang',
    alias: 'l',
    dateColumn: 'ThoiDiemHieuLuc',
    joinSql: 'JOIN dbo.HangThanhVien AS h ON h.MaHang = l.MaHang',
    selectSql: `CONVERT(VARCHAR(23), l.ThoiDiemHieuLuc, 121) AS ThoiDiemHieuLuc,
           l.MaHang,
           h.TenHang,
           h.DiemToiThieu,
           h.TyLeGiamGia`,
    orderSql: (direction) => `l.ThoiDiemHieuLuc ${direction}`,
    emptyLabel: 'lịch sử hạng',
  };

  const HISTORY_DIEM = {
    table: 'dbo.LichSuDiem',
    alias: 'd',
    dateColumn: 'ThoiDiem',
    joinSql: 'JOIN dbo.HoaDon AS hd ON hd.MaHD = d.MaHD',
    selectSql: `d.MaHD,
           CONVERT(VARCHAR(10), hd.NgayLap, 23) AS NgayLap,
           CONVERT(VARCHAR(19), d.ThoiDiem, 120) AS ThoiDiem,
           d.SoDiem,
           d.TrangThaiXet`,
    orderSql: (direction) => `d.ThoiDiem ${direction}, d.MaHD ${direction}`,
    emptyLabel: 'lịch sử cộng điểm',
  };

  async function getLichSu(req, cfg) {
    const { maHV, tuNgay, denNgay, direction, limit } = parseHistoryParams(req);
    const pool = await getPool();
    const member = await pool
      .request()
      .input('MaHV', sql.Int, maHV)
      .query('SELECT MaHV, HoTenHV FROM dbo.HoiVien WHERE MaHV = @MaHV;');
    const hoTenHV = member.recordset[0]?.HoTenHV ?? null;
    if (hoTenHV === null) {
      return {
        ok: true,
        maHV,
        hoTenHV: null,
        tongSoDong: 0,
        rows: [],
        message: `Không tìm thấy hội viên #${maHV}.`,
      };
    }

    const where = [
      `${cfg.alias}.MaHV = @MaHV`,
      ...(tuNgay ? [`${cfg.alias}.${cfg.dateColumn} >= @TuNgay`] : []),
      ...(denNgay ? [`${cfg.alias}.${cfg.dateColumn} < DATEADD(DAY, 1, @DenNgay)`] : []),
    ].join('\n  AND ');

    const applyFilters = (request) => {
      request.input('MaHV', sql.Int, maHV);
      if (tuNgay) request.input('TuNgay', sql.Date, tuNgay);
      if (denNgay) request.input('DenNgay', sql.Date, denNgay);
      return request;
    };

    const count = await applyFilters(pool.request()).query(
      `SELECT COUNT(*) AS TongSoDong FROM ${cfg.table} AS ${cfg.alias}\nWHERE ${where};`,
    );
    const tongSoDong = Number(count.recordset[0]?.TongSoDong ?? 0);

    const rows = await applyFilters(pool.request())
      .input('Limit', sql.Int, limit)
      .query(`
        SELECT TOP (@Limit)
               ${cfg.selectSql}
        FROM ${cfg.table} AS ${cfg.alias}
        ${cfg.joinSql}
        WHERE ${where}
        ORDER BY ${cfg.orderSql(direction)};
      `);

    const result = { ok: true, maHV, hoTenHV, tongSoDong, rows: rows.recordset };
    if (tongSoDong === 0) {
      result.message = `Hội viên #${maHV} (${hoTenHV}) chưa có ${cfg.emptyLabel}.`;
    } else if (tongSoDong > result.rows.length) {
      result.message = `Chỉ hiển thị ${result.rows.length}/${tongSoDong} dòng; thu hẹp khoảng ngày để xem thêm.`;
    }
    return result;
  }

  // GET /api/m2/lich-su-hang?maHV=&tuNgay=&denNgay=&thuTu=&limit=
  router.get('/lich-su-hang', async (req, res) => {
    try {
      res.json(await getLichSu(req, HISTORY_HANG));
    } catch (err) {
      sendErr(res, err);
    }
  });

  // GET /api/m2/lich-su-diem?maHV=&tuNgay=&denNgay=&thuTu=&limit=
  router.get('/lich-su-diem', async (req, res) => {
    try {
      res.json(await getLichSu(req, HISTORY_DIEM));
    } catch (err) {
      sendErr(res, err);
    }
  });

  // =====================================================================
  // DM-04 (KB-04, KT-01 phần cổng): Kiểm tra quyền vào cổng
  // Dùng dbo.fn_CoGoiHieuLuc(@MaHV, @HomNay) trả 1 = có gói còn hiệu lực, 0 = không.
  // =====================================================================

  // GET /api/m2/kiem-tra-quyen-vao-cong?maHV=&ngay=
  // Input: maHV (bắt buộc), ngay? (YYYY-MM-DD; NULL → ngày hệ thống của SQL).
  router.get('/kiem-tra-quyen-vao-cong', async (req, res) => {
    try {
      const maHV = asInt(req.query.maHV, 'maHV');
      const ngay = req.query.ngay ? asDateStr(req.query.ngay, 'ngay') : null;
      const pool = await getPool();

      const check = await pool
        .request()
        .input('MaHV', sql.Int, maHV)
        .input('Ngay', sql.Date, ngay)
        .query(`
          SELECT dbo.fn_CoGoiHieuLuc(@MaHV, ISNULL(@Ngay, CAST(SYSDATETIME() AS DATE))) AS DuocVao,
                 CONVERT(VARCHAR(10), ISNULL(@Ngay, CAST(SYSDATETIME() AS DATE)), 23) AS NgayKiemTra,
                 hv.HoTenHV
          FROM (SELECT 1 AS x) AS t
          LEFT JOIN dbo.HoiVien AS hv ON hv.MaHV = @MaHV;
        `);
      const row = check.recordset[0] || {};
      const duocVao = Boolean(row.DuocVao);

      const goi = await pool
        .request()
        .input('MaHV', sql.Int, maHV)
        .input('Ngay', sql.Date, ngay)
        .query(`
          SELECT g.MaGoiDM,
                 gd.TenGoi,
                 CONVERT(VARCHAR(10), g.NgayBatDau, 23) AS NgayBatDau,
                 CONVERT(VARCHAR(10), g.NgayHetHan, 23) AS NgayHetHan,
                 g.TrangThai
          FROM dbo.GoiDaMua AS g
          JOIN dbo.GoiDichVu AS gd ON gd.MaGoi = g.MaGoi
          WHERE g.MaHV = @MaHV
            AND g.TrangThai = N'Còn hiệu lực'
            AND g.NgayHetHan >= ISNULL(@Ngay, CAST(SYSDATETIME() AS DATE))
          ORDER BY g.NgayHetHan;
        `);

      const hoTenHV = row.HoTenHV ?? null;
      const message = hoTenHV === null
        ? `Không tìm thấy hội viên #${maHV} — ĐÓNG cổng.`
        : duocVao
          ? `MỞ cổng — hội viên #${maHV} (${hoTenHV}) có gói còn hiệu lực.`
          : `ĐÓNG cổng — hội viên #${maHV} (${hoTenHV}) không có gói còn hiệu lực.`;

      res.json({
        ok: true,
        maHV,
        hoTenHV,
        ngay: row.NgayKiemTra ?? ngay,
        duocVao,
        coGoiHieuLuc: duocVao ? 1 : 0,
        goiConHieuLuc: goi.recordset,
        message,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  router.use((_req, res) => {
    sendErr(res, new Error('Endpoint /api/m2 không tồn tại. Xem /api/m2/_info.'), 501);
  });
  return router;
};
