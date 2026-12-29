const express = require("express");
const {
  sql,
  getPool,
  sendErr,
  asInt,
  asDateStr,
  asMoney,
} = require("./_utils");

module.exports = function module1Routes({ getBookingTable }) {
  const router = express.Router();
  const bookingTable = () => getBookingTable();

  // DM-09 (KB-08/V5, KT-06): tra cứu CN công tác của NV/HLV tại ngày D
  router.get("/lich-su-cong-tac", async (req, res) => {
    try {
      const maNV = asInt(req.query.maNV, "MaNV");
      const ngay = asDateStr(req.query.ngay, "ngay");
      const pool = await getPool();

      const maCN = await pool
        .request()
        .input("MaNV", sql.Int, maNV)
        .input("NgayD", sql.Date, ngay)
        .query(
          "SELECT dbo.fn_XacDinhChiNhanhTaiNgay(@MaNV, @NgayD) AS MaCNTaiNgay;",
        );

      const ls = await pool.request().input("MaNV", sql.Int, maNV).query(`
          SELECT ls.MaNV, nv.HoTen, ls.MaCN, cn.TenCN, ls.NgayBatDau, ls.NgayKetThuc,
                 CASE WHEN ls.NgayKetThuc IS NULL THEN N'Đang mở' ELSE N'Đã đóng' END AS TinhTrang
          FROM dbo.LichSuCongTac ls
          JOIN dbo.NhanVien nv ON nv.MaNV = ls.MaNV
          JOIN dbo.ChiNhanh cn ON cn.MaCN = ls.MaCN
          WHERE ls.MaNV = @MaNV
          ORDER BY ls.NgayBatDau DESC;
        `);

      res.json({
        ok: true,
        maNV,
        ngay,
        maCNTaiNgay: maCN.recordset[0]?.MaCNTaiNgay ?? null,
        lichSu: ls.recordset,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // DM-10 (KB-08/V5, KT-06): điều chuyển nhân viên
  router.post("/dieu-chuyen", async (req, res) => {
    try {
      const maNV = asInt(req.body.maNV, "MaNV");
      const maCNMoi = asInt(req.body.maCNMoi, "MaCNMoi");
      const ngayHieuLuc = asDateStr(req.body.ngayHieuLuc, "ngayHieuLuc");
      const pool = await getPool();

      const transfer = await pool
        .request()
        .input("MaNV", sql.Int, maNV)
        .input("MaCNMoi", sql.Int, maCNMoi)
        .input("NgayApDung", sql.Date, ngayHieuLuc)
        .output("DaThayDoi", sql.Bit)
        .execute("dbo.sp_DieuChuyenNhanVien");

      const after = await pool.request().input("MaNV", sql.Int, maNV)
        .query(`SELECT TOP 5 ls.MaNV, ls.MaCN, ls.NgayBatDau, ls.NgayKetThuc
                FROM dbo.LichSuCongTac ls WHERE ls.MaNV = @MaNV ORDER BY ls.NgayBatDau DESC;`);

      const changed = Boolean(transfer.output.DaThayDoi);
      const [year, month, day] = ngayHieuLuc.split("-");
      const ngayHienThi = `${day}/${month}/${year}`;
      res.json({
        ok: true,
        message: changed
          ? `Đã chuyển nhân viên số ${maNV} sang chi nhánh số ${maCNMoi} từ ngày ${ngayHienThi}.`
          : `Nhân viên số ${maNV} đã làm việc tại chi nhánh số ${maCNMoi}; không cần thay đổi.`,
        changed,
        lichSuSau: after.recordset,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // Phụ trợ M1/V5 (không thuộc DM-09..13): thêm mức hoa hồng mới (minh họa trigger append-only)
  router.post("/muc-hoa-hong", async (req, res) => {
    try {
      const soTien = asMoney(req.body.soTienMotBuoi, "soTienMotBuoi");
      const ngayApDung = asDateStr(req.body.ngayApDung, "ngayApDung");
      const pool = await getPool();
      await pool
        .request()
        .input("NgayApDung", sql.Date, ngayApDung)
        .input("SoTien", sql.Decimal(18, 0), soTien)
        .query(
          "INSERT INTO dbo.MucHoaHongPT (NgayApDung, SoTien) VALUES (@NgayApDung, @SoTien);",
        );
      res.json({
        ok: true,
        message: `Đã thêm mức hoa hồng ${soTien.toLocaleString("vi-VN")} đồng mỗi buổi, áp dụng từ ${ngayApDung}.`,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // Phụ trợ M1/V5: demo UPDATE bị TRG_MucHoaHongPT_AppendOnly chặn
  router.post("/muc-hoa-hong/demo-update", async (req, res) => {
    try {
      const ngayApDung = asDateStr(req.body.ngayApDung, "ngayApDung");
      const soTienMoi = asMoney(req.body.soTienMoi, "soTienMoi");
      const pool = await getPool();
      await pool
        .request()
        .input("NgayApDung", sql.Date, ngayApDung)
        .input("SoTienMoi", sql.Decimal(18, 0), soTienMoi)
        .query(
          "UPDATE dbo.MucHoaHongPT SET SoTien = @SoTienMoi WHERE NgayApDung = @NgayApDung;",
        );
      res.json({
        ok: true,
        message:
          "Mức tiền đã được sửa. Đây không phải kết quả mong đợi; hãy báo người quản lý.",
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // Phụ trợ M1/V5: demo DELETE bị TRG_MucHoaHongPT_AppendOnly chặn
  router.post("/muc-hoa-hong/demo-delete", async (req, res) => {
    try {
      const ngayApDung = asDateStr(req.body.ngayApDung, "ngayApDung");
      const pool = await getPool();
      await pool
        .request()
        .input("NgayApDung", sql.Date, ngayApDung)
        .query("DELETE FROM dbo.MucHoaHongPT WHERE NgayApDung = @NgayApDung;");
      res.json({
        ok: true,
        message:
          "Mức tiền đã bị xóa. Đây không phải kết quả mong đợi; hãy báo người quản lý.",
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // DM-11 (KB-09/V5, KT-06): tính hoa hồng PT theo kỳ
  router.post("/tinh-hoa-hong", async (req, res) => {
    try {
      const thang = asInt(req.body.thang, "thang");
      const nam = asInt(req.body.nam, "nam");
      const pool = await getPool();
      await pool
        .request()
        .input("Thang", sql.TinyInt, thang)
        .input("Nam", sql.SmallInt, nam)
        .execute("dbo.sp_TinhHoaHongPT");
      res.json({ ok: true, message: `Đã tính hoa hồng tháng ${thang}/${nam}.` });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // DM-13 (KB-09/V5, KT-06): chốt kỳ hoa hồng
  router.post("/chot-ky", async (req, res) => {
    try {
      const thang = asInt(req.body.thang, "thang");
      const nam = asInt(req.body.nam, "nam");
      const pool = await getPool();
      await pool
        .request()
        .input("Thang", sql.TinyInt, thang)
        .input("Nam", sql.SmallInt, nam)
        .execute("dbo.sp_ChotKyHoaHong");
      res.json({ ok: true, message: `Đã xác nhận hoa hồng tháng ${thang}/${nam}.` });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // Hỗ trợ xem kết quả hoa hồng kỳ (phục vụ DM-11/12/13, KT-06)
  router.get("/hoa-hong", async (req, res) => {
    try {
      const thang = asInt(req.query.thang, "thang");
      const nam = asInt(req.query.nam, "nam");
      const pool = await getPool();

      const ky = await pool
        .request()
        .input("Thang", sql.TinyInt, thang)
        .input("Nam", sql.SmallInt, nam)
        .query(
          "SELECT Thang, Nam, TrangThai, NgayApDung FROM dbo.KyHoaHong WHERE Thang=@Thang AND Nam=@Nam;",
        );

      const rows = await pool
        .request()
        .input("Thang", sql.TinyInt, thang)
        .input("Nam", sql.SmallInt, nam).query(`
        SELECT hh.MaNV AS MaHLV, nv.HoTen, hh.MaCN, cn.TenCN, hh.Thang, hh.Nam,
               hh.SoBuoi, ky.NgayApDung, m.SoTien AS MucHoaHongApDung,
               CAST(hh.SoBuoi AS DECIMAL(18,0)) * m.SoTien AS TongHoaHong
        FROM dbo.HoaHongPT hh
        JOIN dbo.NhanVien nv ON nv.MaNV = hh.MaNV
        JOIN dbo.ChiNhanh cn ON cn.MaCN = hh.MaCN
        JOIN dbo.KyHoaHong ky ON ky.Thang = hh.Thang AND ky.Nam = hh.Nam
        JOIN dbo.MucHoaHongPT m ON m.NgayApDung = ky.NgayApDung
        WHERE hh.Thang = @Thang AND hh.Nam = @Nam
        ORDER BY hh.MaNV, hh.MaCN;`);

      const summary = await pool
        .request()
        .input("Thang", sql.TinyInt, thang)
        .input("Nam", sql.SmallInt, nam).query(`
        SELECT COUNT(*) AS SoDong,
               COALESCE(SUM(hh.SoBuoi), 0) AS TongSoBuoi,
               COALESCE(SUM(CAST(hh.SoBuoi AS DECIMAL(18,0)) * m.SoTien), 0) AS TongTien
        FROM dbo.HoaHongPT hh
        JOIN dbo.KyHoaHong ky ON ky.Thang = hh.Thang AND ky.Nam = hh.Nam
        JOIN dbo.MucHoaHongPT m ON m.NgayApDung = ky.NgayApDung
        WHERE hh.Thang = @Thang AND hh.Nam = @Nam;`);

      res.json({
        ok: true,
        ky: ky.recordset[0] || null,
        summary: summary.recordset[0],
        rows: rows.recordset,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // DM-12 (KB-09/V5, KT-06): xóa kết quả hoa hồng kỳ chưa chốt
  router.delete("/hoa-hong", async (req, res) => {
    try {
      const thang = asInt(req.query.thang ?? req.body?.thang, "thang");
      const nam = asInt(req.query.nam ?? req.body?.nam, "nam");
      const pool = await getPool();
      const r = await pool
        .request()
        .input("Thang", sql.TinyInt, thang)
        .input("Nam", sql.SmallInt, nam)
        .query(
          "DELETE FROM dbo.HoaHongPT WHERE Thang=@Thang AND Nam=@Nam; SELECT @@ROWCOUNT AS deletedCount;",
        );
      const deleted =
        r.recordsets?.[1]?.[0]?.deletedCount ??
        r.recordset?.[0]?.deletedCount ??
        0;
      res.json({
        ok: true,
        message: `Đã xóa ${deleted} kết quả hoa hồng của tháng ${thang}/${nam}.`,
        deletedCount: deleted,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // KT-06 (hỗ trợ KB-08/09, liên quan DM-09/DM-11; không phải DM riêng): đối soát CN tại ngày dạy
  function buildKT06Query(mode) {
    const bt = bookingTable();
    if (mode === "baseline") {
      return `
        SELECT lh.MaHLV, lh.MaCN, COUNT(*) AS SoBuoi
        FROM dbo.${bt} AS lh
        WHERE lh.TrangThai = N'Đã hoàn thành'
          AND lh.ThoiGianBatDau >= @Tu
          AND lh.ThoiGianBatDau <  @Den
        GROUP BY lh.MaHLV, lh.MaCN
        ORDER BY lh.MaHLV, lh.MaCN;`;
    }

    return `
      ;WITH TheoNgay AS (
        SELECT lh.MaHLV,
               CAST(lh.ThoiGianBatDau AS DATE) AS NgayDay,
               COUNT(*) AS SoBuoiNgay
        FROM dbo.${bt} AS lh
        WHERE lh.TrangThai = N'Đã hoàn thành'
          AND lh.ThoiGianBatDau >= @Tu
          AND lh.ThoiGianBatDau <  @Den
        GROUP BY lh.MaHLV, CAST(lh.ThoiGianBatDau AS DATE)
      )
      SELECT t.MaHLV, c.MaCN, SUM(t.SoBuoiNgay) AS SoBuoi
      FROM TheoNgay AS t
      JOIN dbo.LichSuCongTac AS c
        ON c.MaNV = t.MaHLV
       AND c.NgayBatDau <= t.NgayDay
       AND (c.NgayKetThuc IS NULL OR c.NgayKetThuc >= t.NgayDay)
      GROUP BY t.MaHLV, c.MaCN
      ORDER BY t.MaHLV, c.MaCN;`;
  }

  router.get("/kt06/baseline", async (req, res) => {
    try {
      const tu = asDateStr(req.query.tu || "2026-06-01", "tu");
      const den = asDateStr(req.query.den || "2026-07-01", "den");
      const pool = await getPool();
      const r = await pool
        .request()
        .input("Tu", sql.Date, tu)
        .input("Den", sql.Date, den)
        .query(buildKT06Query("baseline"));
      res.json({
        ok: true,
        mode: "baseline",
        tu,
        den,
        bookingTable: bookingTable(),
        rowCount: r.recordset.length,
        rows: r.recordset,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  router.get("/kt06/optimized", async (req, res) => {
    try {
      const tu = asDateStr(req.query.tu || "2026-06-01", "tu");
      const den = asDateStr(req.query.den || "2026-07-01", "den");
      const pool = await getPool();
      const r = await pool
        .request()
        .input("Tu", sql.Date, tu)
        .input("Den", sql.Date, den)
        .query(buildKT06Query("optimized"));
      res.json({
        ok: true,
        mode: "optimized",
        tu,
        den,
        bookingTable: bookingTable(),
        rowCount: r.recordset.length,
        rows: r.recordset,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  router.get("/kt06/compare", async (req, res) => {
    try {
      const tu = asDateStr(req.query.tu || "2026-06-01", "tu");
      const den = asDateStr(req.query.den || "2026-07-01", "den");
      const thang = asInt(req.query.thang || "6", "thang");
      const nam = asInt(req.query.nam || "2026", "nam");
      const periodStart = `${String(nam).padStart(4, "0")}-${String(thang).padStart(2, "0")}-01`;
      const periodDate = new Date(`${periodStart}T00:00:00Z`);
      const periodEndDate = new Date(periodDate);
      periodEndDate.setUTCMonth(periodEndDate.getUTCMonth() + 1);
      const periodEnd = periodEndDate.toISOString().slice(0, 10);
      if (tu !== periodStart || den !== periodEnd) {
        const err = new Error(
          `Khoảng ngày đối soát phải trùng kỳ hoa hồng ${thang}/${nam}: ${periodStart} đến trước ${periodEnd}.`,
        );
        err.statusCode = 400;
        throw err;
      }
      const pool = await getPool();

      const [baseline, optimized, hoahong] = await Promise.all([
        pool
          .request()
          .input("Tu", sql.Date, tu)
          .input("Den", sql.Date, den)
          .query(buildKT06Query("baseline")),
        pool
          .request()
          .input("Tu", sql.Date, tu)
          .input("Den", sql.Date, den)
          .query(buildKT06Query("optimized")),
        pool
          .request()
          .input("Thang", sql.TinyInt, thang)
          .input("Nam", sql.SmallInt, nam)
          .query(
            "SELECT MaNV AS MaHLV, MaCN, SoBuoi FROM dbo.HoaHongPT WHERE Thang=@Thang AND Nam=@Nam ORDER BY MaNV, MaCN;",
          ),
      ]);

      const transferRequest = pool.request();
      transferRequest.input("Tu", sql.Date, tu);
      transferRequest.input("Den", sql.Date, den);
      const transfers = await transferRequest.query(`
        SELECT ls.MaNV,
               nv.HoTen,
               prev.MaCN AS MaCNCu,
               ls.MaCN AS MaCNMoi,
               ls.NgayBatDau AS NgayApDung
        FROM dbo.LichSuCongTac AS ls
        JOIN dbo.NhanVien AS nv ON nv.MaNV = ls.MaNV
        OUTER APPLY (
            SELECT TOP (1) p.MaCN
            FROM dbo.LichSuCongTac AS p
            WHERE p.MaNV = ls.MaNV
              AND p.NgayBatDau < ls.NgayBatDau
            ORDER BY p.NgayBatDau DESC
        ) AS prev
        WHERE ls.NgayBatDau >= @Tu
          AND ls.NgayBatDau < @Den
          AND prev.MaCN IS NOT NULL
          AND prev.MaCN <> ls.MaCN
        ORDER BY ls.NgayBatDau, ls.MaNV;`);

      const key = (r) => `${r.MaHLV}|${r.MaCN}|${r.SoBuoi}`;
      const baseKeys = new Set(baseline.recordset.map(key));
      const optKeys = new Set(optimized.recordset.map(key));
      const hhKeys = new Set(hoahong.recordset.map(key));
      const diff = (a, b) => ({
        onlyInA: [...a].filter((x) => !b.has(x)),
        onlyInB: [...b].filter((x) => !a.has(x)),
      });
      const baseVsOpt = diff(baseKeys, optKeys);
      const optVsHH = diff(optKeys, hhKeys);
      const parseKey = (value) => {
        const [MaHLV, MaCN, SoBuoi] = String(value).split("|");
        return {
          MaHLV: Number(MaHLV),
          MaCN: Number(MaCN),
          SoBuoi: Number(SoBuoi),
        };
      };
      const baseVsOptRows = [
        ...baseVsOpt.onlyInA.map((value) => ({ ...parseKey(value), ViTri: "Chỉ có ở cách tính theo lịch hẹn" })),
        ...baseVsOpt.onlyInB.map((value) => ({ ...parseKey(value), ViTri: "Chỉ có ở cách tính theo ngày làm việc" })),
      ];
      const storedDifferences = [
        ...optVsHH.onlyInA.map((value) => ({ ...parseKey(value), ViTri: "Thiếu trong HoaHongPT" })),
        ...optVsHH.onlyInB.map((value) => ({ ...parseKey(value), ViTri: "Chỉ có trong HoaHongPT" })),
      ];

      res.json({
        ok: true,
        tu,
        den,
        thang,
        nam,
        bookingTable: bookingTable(),
        baseline: {
          rowCount: baseline.recordset.length,
          rows: baseline.recordset,
        },
        optimized: {
          rowCount: optimized.recordset.length,
          rows: optimized.recordset,
        },
        hoaHong: {
          rowCount: hoahong.recordset.length,
          rows: hoahong.recordset,
        },
        transfers: transfers.recordset,
        compare: {
          baselineVsOptimized: baseVsOpt,
          optimizedVsHoaHong: optVsHH,
          soDongLech: optVsHH.onlyInA.length + optVsHH.onlyInB.length,
          baseVsOptRows,
          storedDifferences,
        },
        measured: {
          note: "Chưa có số liệu đo STATISTICS IO/TIME mới cho dbo.LichHenPT; xem docs/log_kt06.md sau khi chạy lại scripts/04_tests/30_test_facility.sql.",
          baseline: null,
          optimized: null,
        },
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // =====================================================================
  // PHẦN API DEMO ĐỘC LẬP CHO 5 PROC + 4 FUNCTION CỦA MODULE MEMBERSHIP
  // (scripts/02_programmability/10_procs_membership.sql & 00_functions.sql)
  // Không đụng dbo.usp_ThanhToan_HoaDon (luồng thanh toán của M2/Thảo).
  // Lưu ý quan trọng: 3 proc con (usp_DangKy_HV, usp_Tao_GoiDaMua,
  // usp_Loyalty_GhiDiem) KHÔNG tự BEGIN/COMMIT và ném lỗi 50010 nếu
  // @@TRANCOUNT = 0 → API tự mở transaction qua withTransaction().
  // =====================================================================

  // Kiểm tra CCCD đúng 12 chữ số (khớp CK_HoiVien_CCCD trong 01_tables.sql)
  function asCCCD(value, name) {
    if (typeof value !== "string" || !/^\d{12}$/.test(value)) {
      throw new Error(`${name} phải gồm đúng 12 chữ số.`);
    }
    return value;
  }

  // Kiểm tra SĐT đúng 10 chữ số, bắt đầu bằng 0 (khớp CK_HoiVien_SDT)
  function asSDT(value, name) {
    if (typeof value !== "string" || !/^0\d{9}$/.test(value)) {
      throw new Error(`${name} phải gồm đúng 10 chữ số và bắt đầu bằng 0.`);
    }
    return value;
  }

  // Chuyển chuỗi ISO datetime tùy chọn thành đối tượng Date (giữ nguyên giờ tường
  // theo UTC) để truyền cho sql.DateTime2(3) mà không bị tedious lệch múi giờ -7h.
  // Trả về null khi không truyền → SQL proc dùng SYSDATETIME().
  function asDateTime2(value, name) {
    if (value === undefined || value === null || value === "") return null;
    if (typeof value !== "string") {
      throw new Error(`${name} phải là chuỗi ISO datetime hợp lệ (vd: 2026-06-01T00:00:01).`);
    }
    const m = value
      .trim()
      .match(/^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.(\d{1,3}))?)?(?:Z)?$/);
    if (!m) {
      throw new Error(`${name} phải là chuỗi ISO datetime hợp lệ (vd: 2026-06-01T00:00:01).`);
    }
    const [, y, mo, d, h, mi, s = "00", ms = "0"] = m;
    const parsed = new Date(`${y}-${mo}-${d}T${h}:${mi}:${s}.${ms.padEnd(3, "0")}Z`);
    if (
      Number.isNaN(parsed.getTime()) ||
      parsed.getUTCFullYear() !== Number(y) ||
      parsed.getUTCMonth() + 1 !== Number(mo) ||
      parsed.getUTCDate() !== Number(d)
    ) {
      throw new Error(`${name} không phải ngày/giờ hợp lệ.`);
    }
    return parsed;
  }

  // Mở transaction cho các proc con, tự COMMIT khi thành công / ROLLBACK khi lỗi.
  // Lưu ý: mssql v11 Transaction không có thuộc tính `isActive`, nên theo dõi qua
  // sự kiện 'rollback' và cờ `_aborted` để tránh rò rỉ transaction chưa đóng.
  async function withTransaction(callback) {
    const pool = await getPool();
    const transaction = pool.transaction();
    await transaction.begin();
    let rolledBack = false;
    transaction.on("rollback", () => {
      rolledBack = true;
    });
    try {
      const result = await callback(transaction.request());
      await transaction.commit();
      return result;
    } catch (err) {
      if (!rolledBack && !transaction._aborted) {
        await transaction.rollback().catch(() => {});
      }
      throw err;
    }
  }

  // 5.1 POST /api/m1/dang-ky-hoi-vien
  // Gọi dbo.usp_DangKy_HV trong transaction (bắt buộc để tránh 50010).
  // Input: HoTenHV, GioiTinh, NgaySinh, CCCD, SDTHV, Email?, NgayDangKy, Now?
  // Output: @MaHV INT, @TaoMoi BIT (1 = tạo mới, 0 = trả mã hồ sơ cũ).
  // Lỗi SQL có thể gặp: 50010 (thiếu transaction), 50014 (SĐT/CCCD trùng người khác),
  // 50017 (chưa có hạng Silver), 547 (vi phạm CHECK/FK) → sendErr trả status 400.
  router.post("/dang-ky-hoi-vien", async (req, res) => {
    try {
      const hoTenHV = req.body?.hoTenHV;
      const gioiTinh = req.body?.gioiTinh;
      const ngaySinh = asDateStr(req.body?.ngaySinh, "ngaySinh");
      const cccd = asCCCD(req.body?.cccd, "cccd");
      const sdtHV = asSDT(req.body?.sdtHV, "sdtHV");
      const email =
        typeof req.body?.email === "string" && req.body.email.trim()
          ? req.body.email.trim()
          : null;
      const ngayDangKy = asDateStr(req.body?.ngayDangKy, "ngayDangKy");
      const now = asDateTime2(req.body?.now, "now");

      if (typeof hoTenHV !== "string" || !hoTenHV.trim() || hoTenHV.trim().length > 100) {
        throw new Error("hoTenHV không được để trống và tối đa 100 ký tự.");
      }
      if (!["Nam", "Nữ", "Khác"].includes(gioiTinh)) {
        throw new Error("gioiTinh phải là Nam, Nữ hoặc Khác.");
      }
      if (email !== null && (email.length > 100 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email))) {
        throw new Error("email không đúng định dạng hoặc vượt quá 100 ký tự.");
      }
      if (ngayDangKy < ngaySinh) {
        throw new Error("ngayDangKy phải lớn hơn hoặc bằng ngaySinh.");
      }

      const result = await withTransaction(async (request) =>
        request
          .input("HoTenHV", sql.NVarChar(100), hoTenHV.trim())
          .input("GioiTinh", sql.NVarChar(4), gioiTinh)
          .input("NgaySinh", sql.Date, ngaySinh)
          .input("CCCD", sql.VarChar(12), cccd)
          .input("SDTHV", sql.VarChar(10), sdtHV)
          .input("Email", sql.VarChar(100), email)
          .input("NgayDangKy", sql.Date, ngayDangKy)
          .input("Now", sql.DateTime2(3), now)
          .output("MaHV", sql.Int)
          .output("TaoMoi", sql.Bit)
          .execute("dbo.usp_DangKy_HV"),
      );

      const maHV = result.output.MaHV;
      const taoMoi = Boolean(result.output.TaoMoi);
      res.json({
        ok: true,
        maHV,
        taoMoi,
        message: taoMoi
          ? `Đã đăng ký hội viên mới, mã HV = ${maHV} (hạng Silver).`
          : `SĐT/CCCD đã tồn tại, trả về mã hội viên cũ ${maHV}.`,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // 5.2 POST /api/m1/tao-goi-da-mua
  // Gọi dbo.usp_Tao_GoiDaMua trong transaction (proc con → tránh 50010).
  // Input: @MaHD INT, @STT SMALLINT (dòng ChiTietHoaDonGoi đã tồn tại).
  // Output: @MaGoiDM INT (mã GoiDaMua vừa tạo).
  // Lỗi có thể gặp: 50010 (thiếu transaction), 50017 (dòng gói không tồn tại /
  // hóa đơn thiếu hội viên), 50004 (chi nhánh không hoạt động hoặc thiếu tiện ích).
  router.post("/tao-goi-da-mua", async (req, res) => {
    try {
      const maHD = asInt(req.body?.maHD, "maHD");
      const stt = asInt(req.body?.stt, "stt");
      if (stt < 1 || stt > 32767) {
        throw new Error("stt phải nằm trong khoảng 1..32767 (SMALLINT).");
      }

      const result = await withTransaction(async (request) =>
        request
          .input("MaHD", sql.Int, maHD)
          .input("STT", sql.SmallInt, stt)
          .output("MaGoiDM", sql.Int)
          .execute("dbo.usp_Tao_GoiDaMua"),
      );

      const maGoiDM = result.output.MaGoiDM;
      res.json({
        ok: true,
        maGoiDM,
        message: `Đã tạo gói đã mua số ${maGoiDM} từ hóa đơn ${maHD}, dòng ${stt}.`,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // 5.3 POST /api/m1/ghi-diem
  // Gọi dbo.usp_Loyalty_GhiDiem trong transaction (proc con → tránh 50010).
  // Input: @MaHD INT, @MaHV INT, @TongTienHang DECIMAL(18,0), @NgayLap DATE, @Now?
  // Output: @SoDiem INT (FLOOR(TongTienHang/100000)), @HangMoi INT (NULL nếu không đổi hạng).
  // HangThanhVien.MaHang đã chuyển sang INT IDENTITY(1,1) khớp @Ung INT và @HangMoi INT OUTPUT.
  router.post("/ghi-diem", async (req, res) => {
    try {
      const maHD = asInt(req.body?.maHD, "maHD");
      const maHV = asInt(req.body?.maHV, "maHV");
      const tongTienHang = asMoney(req.body?.tongTienHang, "tongTienHang");
      const ngayLap = asDateStr(req.body?.ngayLap, "ngayLap");
      const now = asDateTime2(req.body?.now, "now");

      const result = await withTransaction(async (request) =>
        request
          .input("MaHD", sql.Int, maHD)
          .input("MaHV", sql.Int, maHV)
          .input("TongTienHang", sql.Decimal(18, 0), tongTienHang)
          .input("NgayLap", sql.Date, ngayLap)
          .input("Now", sql.DateTime2(3), now)
          .output("SoDiem", sql.Int)
          .output("HangMoi", sql.Int)
          .execute("dbo.usp_Loyalty_GhiDiem"),
      );

      const soDiem = result.output.SoDiem;
      const hangMoi = result.output.HangMoi;
      res.json({
        ok: true,
        soDiem,
        hangMoi,
        message: `Đã ghi ${soDiem} điểm cho hội viên ${maHV} từ hóa đơn ${maHD}.`,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // 5.4 POST /api/m1/job-het-han-goi
  // Gọi dbo.usp_Job_HetHanGoi(@Now): một lệnh UPDATE đơn lẻ, idempotent, không cần transaction API.
  // Input: now? (ISO datetime; NULL → SYSDATETIME() trong SQL).
  router.post("/job-het-han-goi", async (req, res) => {
    try {
      const now = asDateTime2(req.body?.now, "now");
      const pool = await getPool();
      await pool
        .request()
        .input("Now", sql.DateTime2(3), now)
        .execute("dbo.usp_Job_HetHanGoi");
      res.json({ ok: true, message: "Đã xử lý hết hạn gói." });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // 5.5 POST /api/m1/job-het-han-diem
  // Gọi dbo.usp_Job_HetHanDiem(@Now): proc tự BEGIN TRAN / COMMIT nội bộ, idempotent.
  // Input: now? (ISO datetime; NULL → SYSDATETIME() trong SQL).
  // [Cần xác nhận] Thời điểm @Now ghi LichSuHang không được đẩy lên 1 ms khi trùng
  // ThoiDiemHieuLuc cũ (khác usp_Loyalty_GhiDiem), mã SQL gốc giữ nguyên.
  router.post("/job-het-han-diem", async (req, res) => {
    try {
      const now = asDateTime2(req.body?.now, "now");
      const pool = await getPool();
      await pool
        .request()
        .input("Now", sql.DateTime2(3), now)
        .execute("dbo.usp_Job_HetHanDiem");
      res.json({ ok: true, message: "Đã xử lý hết hạn điểm." });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // 5.6 GET /api/m1/co-goi-hieu-luc
  // Gọi dbo.fn_CoGoiHieuLuc(@MaHV, @HomNay) → BIT (1 = có gói còn hiệu lực).
  // Input: maHV (bắt buộc), homNay? (YYYY-MM-DD; NULL → ngày hệ thống của SQL).
  router.get("/co-goi-hieu-luc", async (req, res) => {
    try {
      const maHV = asInt(req.query.maHV, "maHV");
      const homNay = req.query.homNay ? asDateStr(req.query.homNay, "homNay") : null;
      const pool = await getPool();
      const r = await pool
        .request()
        .input("MaHV", sql.Int, maHV)
        .input("HomNay", sql.Date, homNay)
        .query(
          "SELECT dbo.fn_CoGoiHieuLuc(@MaHV, ISNULL(@HomNay, CAST(SYSDATETIME() AS DATE))) AS coGoiHieuLuc, " +
            "CONVERT(VARCHAR(10), ISNULL(@HomNay, CAST(SYSDATETIME() AS DATE)), 23) AS homNay;",
        );
      const row = r.recordset[0];
      res.json({
        ok: true,
        maHV,
        homNay: row?.homNay ?? homNay,
        coGoiHieuLuc: row?.coGoiHieuLuc ? 1 : 0,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // 5.7 GET /api/m1/ty-le-giam
  // Gọi dbo.fn_TraHang_TyLeGiam(@MaHV) → bảng 1 dòng TyLeGiamGia (mặc định 0).
  router.get("/ty-le-giam", async (req, res) => {
    try {
      const maHV = asInt(req.query.maHV, "maHV");
      const pool = await getPool();
      const r = await pool
        .request()
        .input("MaHV", sql.Int, maHV)
        .query("SELECT TyLeGiamGia FROM dbo.fn_TraHang_TyLeGiam(@MaHV);");
      res.json({
        ok: true,
        maHV,
        tyLeGiamGia: Number(r.recordset[0]?.TyLeGiamGia ?? 0),
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // 5.8 GET /api/m1/tien-ich
  // Gọi dbo.fn_TienIchChoLoaiGoi(@LoaiGoi) → NVARCHAR(100) (NULL nếu loại không khớp).
  // Input: loaiGoi (Gym, Yoga, PT 1-1, Spa).
  router.get("/tien-ich", async (req, res) => {
    try {
      const loaiGoi = typeof req.query.loaiGoi === "string" ? req.query.loaiGoi.trim() : "";
      if (!loaiGoi || loaiGoi.length > 10) {
        throw new Error("loaiGoi là bắt buộc và tối đa 10 ký tự (Gym, Yoga, PT 1-1, Spa).");
      }
      const pool = await getPool();
      const r = await pool
        .request()
        .input("LoaiGoi", sql.NVarChar(10), loaiGoi)
        .query("SELECT dbo.fn_TienIchChoLoaiGoi(@LoaiGoi) AS tenTienIch;");
      res.json({
        ok: true,
        loaiGoi,
        tenTienIch: r.recordset[0]?.tenTienIch ?? null,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // 5.9 GET /api/m1/so-buoi-con-lai
  // Gọi dbo.fn_SoBuoiPTConLai(@MaGoiDM) → bảng (SoBuoiConLai, SoBuoiCoTheDat).
  // Trả null nếu @MaGoiDM không tồn tại (hàm trả về 0 dòng).
  router.get("/so-buoi-con-lai", async (req, res) => {
    try {
      const maGoiDM = asInt(req.query.maGoiDM, "maGoiDM");
      const pool = await getPool();
      const r = await pool
        .request()
        .input("MaGoiDM", sql.Int, maGoiDM)
        .query("SELECT SoBuoiConLai, SoBuoiCoTheDat FROM dbo.fn_SoBuoiPTConLai(@MaGoiDM);");
      const row = r.recordset[0];
      res.json({
        ok: true,
        maGoiDM,
        soBuoiConLai: row?.SoBuoiConLai ?? null,
        soBuoiCoTheDat: row?.SoBuoiCoTheDat ?? null,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  return router;
};
