const express = require('express');
const { sql, getPool, sendErr, asInt } = require('./_utils');

// Internal demo lookup only. This route has no authentication and must not be
// used on a public deployment. It returns one member's data for a supplied ID.
module.exports = function memberPortalRoutes() {
  const router = express.Router();

  router.post('/lookup', async (req, res) => {
    try {
      const maHV = asInt(req.body?.maHV, 'maHV');
      if (maHV < 1) throw new Error('Mã hội viên phải là số nguyên dương.');
      const pool = await getPool();
      const memberResult = await pool.request().input('MaHV', sql.Int, maHV).query(`
        SELECT MaHV, HoTenHV, GioiTinh,
               CONVERT(VARCHAR(10), NgaySinh, 23) AS NgaySinh,
               SDTHV, Email,
               CONVERT(VARCHAR(10), NgayDangKy, 23) AS NgayDangKy,
               DiemTichLuy
        FROM dbo.HoiVien
        WHERE MaHV = @MaHV;
      `);
      const member = memberResult.recordset[0];
      if (!member) {
        return res.status(404).json({ ok: false, error: `Không tìm thấy hội viên #${maHV}.` });
      }

      const [rankResult, membershipsResult, pointsResult, invoicesResult, bookingsResult] = await Promise.all([
        pool.request().input('MaHV', sql.Int, maHV).query(`
          SELECT TOP (1) h.TenHang, h.DiemToiThieu, h.TyLeGiamGia,
                 CONVERT(VARCHAR(19), l.ThoiDiemHieuLuc, 120) AS ThoiDiemHieuLuc
          FROM dbo.LichSuHang AS l
          JOIN dbo.HangThanhVien AS h ON h.MaHang = l.MaHang
          WHERE l.MaHV = @MaHV
          ORDER BY l.ThoiDiemHieuLuc DESC;
        `),
        pool.request().input('MaHV', sql.Int, maHV).query(`
          SELECT TOP (30) g.MaGoiDM, gd.TenGoi, gd.LoaiGoi, gd.ThoiHan, gd.SoBuoiPT,
                 CONVERT(VARCHAR(10), g.NgayBatDau, 23) AS NgayBatDau,
                 CONVERT(VARCHAR(10), g.NgayHetHan, 23) AS NgayHetHan,
                 g.TrangThai,
                 CASE WHEN g.TrangThai = N'Còn hiệu lực'
                        AND g.NgayBatDau <= CAST(SYSDATETIME() AS DATE)
                        AND g.NgayHetHan >= CAST(SYSDATETIME() AS DATE)
                      THEN 1 ELSE 0 END AS DangHoatDong
          FROM dbo.GoiDaMua AS g
          JOIN dbo.GoiDichVu AS gd ON gd.MaGoi = g.MaGoi
          WHERE g.MaHV = @MaHV
          ORDER BY g.NgayHetHan DESC, g.MaGoiDM DESC;
        `),
        pool.request().input('MaHV', sql.Int, maHV).query(`
          SELECT TOP (10) d.MaHD, CONVERT(VARCHAR(10), hd.NgayLap, 23) AS NgayLap,
                 d.SoDiem, d.TrangThaiXet
          FROM dbo.LichSuDiem AS d
          JOIN dbo.HoaDon AS hd ON hd.MaHD = d.MaHD
          WHERE d.MaHV = @MaHV
          ORDER BY d.ThoiDiem DESC, d.MaHD DESC;
        `),
        pool.request().input('MaHV', sql.Int, maHV).query(`
          SELECT TOP (20) hd.MaHD, CONVERT(VARCHAR(10), hd.NgayLap, 23) AS NgayLap,
                 cn.TenCN, hd.HinhThucThanhToan, hd.GiamGia,
                 CAST(COALESCE(t.TongTienHang, 0) - hd.GiamGia AS DECIMAL(15,0)) AS SoTienThanhToan
          FROM dbo.HoaDon AS hd
          JOIN dbo.ChiNhanh AS cn ON cn.MaCN = hd.MaCN
          OUTER APPLY (
            SELECT SUM(CAST(ct.SoLuong AS DECIMAL(18,0)) * ct.DonGia) AS TongTienHang
            FROM dbo.ChiTietHoaDon AS ct WHERE ct.MaHD = hd.MaHD
          ) AS t
          WHERE hd.MaHV = @MaHV
          ORDER BY hd.NgayLap DESC, hd.MaHD DESC;
        `),
        pool.request().input('MaHV', sql.Int, maHV).query(`
          SELECT TOP (20) lh.MaLichHen, lh.MaGoiDM,
                 COALESCE(lh.MaHV, dm.MaHV) AS MaHV,
                 nv.HoTen AS TenHLV, cn.TenCN,
                 CONVERT(VARCHAR(19), lh.ThoiGianBatDau, 120) AS ThoiGianBatDau,
                 CONVERT(VARCHAR(19), lh.ThoiGianKetThuc, 120) AS ThoiGianKetThuc,
                 lh.TrangThai, dg.DiemDanhGia, dg.NhanXet
          FROM dbo.LichHenPT AS lh
          JOIN dbo.GoiDaMua AS dm ON dm.MaGoiDM = lh.MaGoiDM
          LEFT JOIN dbo.NhanVien AS nv ON nv.MaNV = lh.MaHLV
          LEFT JOIN dbo.ChiNhanh AS cn ON cn.MaCN = lh.MaCN
          LEFT JOIN dbo.DanhGiaHLV AS dg ON dg.MaLichHen = lh.MaLichHen
          WHERE COALESCE(lh.MaHV, dm.MaHV) = @MaHV
          ORDER BY lh.ThoiGianBatDau DESC, lh.MaLichHen DESC;
        `),
      ]);

      res.set('Cache-Control', 'no-store');
      res.json({
        ok: true,
        demo: true,
        member,
        rank: rankResult.recordset[0] || null,
        memberships: membershipsResult.recordset,
        points: pointsResult.recordset,
        invoices: invoicesResult.recordset,
        bookings: bookingsResult.recordset,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  return router;
};
