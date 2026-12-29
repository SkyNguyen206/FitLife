const express = require('express');
const { sql, getPool, sendErr, asInt, asDateStr } = require('./_utils');

/**
 * WORKPLACE: app/routes/module4.js
 * Phân công: xem docs/Phan_cong_GĐ2.md (M4 - Hóa đơn & Báo cáo)
 * DM-02 (KB-02, KT-03): Lập hóa đơn bán lẻ/mua gói (Thêm)
 * DM-14 (KB-10, KT-03): Báo cáo doanh thu theo chi nhánh/kỳ (Thống kê)
 * DM-15 (KB-10, KT-03): Báo cáo tỷ lệ lấp đầy theo khung giờ (Thống kê)
 *
 * Đối tượng CSDL sử dụng:
 *  - dbo.usp_ThanhToan_HoaDon + dbo.tvp_DongHoaDon (DM-02)
 *  - dbo.usp_BaoCao_DoanhThu (DM-14)
 *  - dbo.usp_BaoCao_TyLeLapDay + dbo.fn_LapDayTheoGio (DM-15)
 *  - dbo.usp_DoiSoat_DoanhThu (hỗ trợ minh chứng KT-03)
 */
module.exports = function module4Routes() {
  const router = express.Router();

  const HINH_THUC_THANH_TOAN = ['Tiền mặt', 'VNPay', 'Thẻ'];
  const CAP_DO_BAO_CAO = ['NGAY', 'THANG', 'QUY', 'NAM'];

  function asOptionalInt(value, name) {
    if (value === undefined || value === null || String(value).trim() === '') return null;
    const n = asInt(value, name);
    if (n < 1) throw new Error(`${name} phải là số nguyên dương.`);
    return n;
  }

  function asCCCD(value, name) {
    if (typeof value !== 'string' || !/^\d{12}$/.test(value.trim())) {
      throw new Error(`${name} phải gồm đúng 12 chữ số.`);
    }
    return value.trim();
  }

  function asSDT(value, name) {
    if (typeof value !== 'string' || !/^0\d{9}$/.test(value.trim())) {
      throw new Error(`${name} phải gồm đúng 10 chữ số và bắt đầu bằng 0.`);
    }
    return value.trim();
  }

  function asPhoneOrNull(value, name) {
    if (value === undefined || value === null || String(value).trim() === '') return null;
    return asSDT(String(value), name);
  }

  function asCCCDOrNull(value, name) {
    if (value === undefined || value === null || String(value).trim() === '') return null;
    return asCCCD(String(value), name);
  }

  function asEmailOrNull(value, name) {
    if (value === undefined || value === null || String(value).trim() === '') return null;
    const email = String(value).trim();
    if (email.length > 100 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      throw new Error(`${name} không đúng định dạng hoặc vượt quá 100 ký tự.`);
    }
    return email;
  }

  function asTextOrNull(value, maxLen, name) {
    if (value === undefined || value === null) return null;
    const s = String(value).trim();
    if (!s) return null;
    if (s.length > maxLen) {
      throw new Error(`${name} tối đa ${maxLen} ký tự.`);
    }
    return s;
  }

  router.get('/_info', (_req, res) => {
    res.json({
      ok: true,
      module: 'M4',
      scope: 'Hóa đơn & Báo cáo',
      kbs: ['KB-02', 'KB-10'],
      dms: ['DM-02', 'DM-14', 'DM-15'],
      kts: ['KT-03'],
      workplace: {
        route: 'app/routes/module4.js',
        ui: 'app/public/js/module4.js',
        sql: [
          'scripts/02_programmability/20_procs_sales.sql',
          'scripts/01_schema/01_tables.sql',
          'scripts/01_schema/02_indexes.sql',
          'scripts/04_tests/20_test_sales.sql',
        ],
      },
      implementedObjects: {
        procedures: [
          'usp_ThanhToan_HoaDon',
          'usp_BaoCao_DoanhThu',
          'usp_BaoCao_TyLeLapDay',
          'usp_TongHop_DoanhThu',
          'usp_Job_TongHopLapDay',
          'usp_DoiSoat_DoanhThu',
        ],
        functions: ['fn_LapDayTheoGio', 'fn_TraHang_TyLeGiam'],
        types: ['tvp_DongHoaDon'],
        tables: ['TongHopDoanhThuNgay', 'TongHopLapDayGio'],
        indexes: ['IX_HoaDon_MaCN_NgayLap', 'IX_ChiTietHoaDonSP_MaSP'],
      },
      demoEndpoints: {
        routeFile: 'app/routes/module4.js',
        endpoints: [
          { method: 'GET', path: '/api/m4/danh-muc', note: 'Chi nhánh, nhân viên bán hàng/lễ tân, sản phẩm kèm tồn kho, gói dịch vụ' },
          { method: 'POST', path: '/api/m4/lap-hoa-don', dm: 'DM-02', sp: 'usp_ThanhToan_HoaDon', type: 'tvp_DongHoaDon' },
          { method: 'GET', path: '/api/m4/bao-cao-doanh-thu', dm: 'DM-14', sp: 'usp_BaoCao_DoanhThu' },
          { method: 'GET', path: '/api/m4/bao-cao-ty-le-lap-day', dm: 'DM-15', sp: 'usp_BaoCao_TyLeLapDay', fn: 'fn_LapDayTheoGio' },
          { method: 'GET', path: '/api/m4/doi-soat-doanh-thu', sp: 'usp_DoiSoat_DoanhThu' },
        ],
      },
      note: 'DM-02 dùng chung usp_ThanhToan_HoaDon với M2; gói mới tự đăng ký hội viên trong cùng transaction.',
    });
  });

  // =====================================================================
  // Danh mục dùng cho form M4
  // =====================================================================

  // GET /api/m4/public-catalog
  // Only fields intended for the public website; no staff or inventory data.
  router.get('/public-catalog', async (_req, res) => {
    try {
      const pool = await getPool();
      const branches = await pool.request().query(`
        SELECT MaCN, TenCN, DiaChi, SDT, GioMo, GioDong
        FROM dbo.ChiNhanh
        WHERE TrangThai = N'Đang hoạt động'
        ORDER BY MaCN;
      `);
      const packages = await pool.request().query(`
        SELECT MaGoi, TenGoi, LoaiGoi, ThoiHan, SoBuoiPT, GiaBan
        FROM dbo.GoiDichVu
        ORDER BY MaGoi;
      `);
      res.set('Cache-Control', 'public, max-age=300');
      res.json({ ok: true, chiNhanh: branches.recordset, goiDichVu: packages.recordset });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // GET /api/m4/danh-muc?maCN=1
  router.get('/danh-muc', async (req, res) => {
    try {
      const maCN = asOptionalInt(req.query.maCN, 'maCN');
      const pool = await getPool();

      const chiNhanh = await pool.request().query(`
        SELECT MaCN, TenCN, SucChua, GioMo, GioDong
        FROM dbo.ChiNhanh
        WHERE TrangThai = N'Đang hoạt động'
        ORDER BY MaCN;
      `);

      const goiDichVu = await pool.request().query(`
        SELECT MaGoi, TenGoi, LoaiGoi, ThoiHan, SoBuoiPT, GiaBan
        FROM dbo.GoiDichVu
        ORDER BY MaGoi;
      `);

      const nhanVien = await pool.request().query(`
        SELECT DISTINCT nv.MaNV, nv.HoTen, nv.ChucVu, ls.MaCN
        FROM dbo.NhanVien AS nv
        JOIN dbo.LichSuCongTac AS ls
          ON ls.MaNV = nv.MaNV AND ls.NgayKetThuc IS NULL
        JOIN dbo.ChiNhanh AS cn
          ON cn.MaCN = ls.MaCN
        WHERE nv.TrangThai = N'Đang làm'
          AND nv.ChucVu IN (N'Nhân viên bán hàng', N'Lễ tân')
          AND cn.TrangThai = N'Đang hoạt động'
        ORDER BY ls.MaCN, nv.MaNV;
      `);

      const spRequest = pool.request();
      let stockJoin = 'LEFT JOIN dbo.TonKho AS tk ON tk.MaSP = sp.MaSP AND tk.MaCN = @MaCN';
      if (maCN === null) {
        // Không chọn chi nhánh: trả tổng tồn kho hiển thị (UI luôn truyền maCN),
        // đồng thời vẫn giữ đủ cột để form không bị lỗi.
        stockJoin = 'LEFT JOIN (SELECT MaSP, SUM(SoLuongTon) AS SoLuongTon FROM dbo.TonKho GROUP BY MaSP) AS tk ON tk.MaSP = sp.MaSP';
      } else {
        spRequest.input('MaCN', sql.Int, maCN);
      }

      const sanPham = await spRequest.query(`
        SELECT sp.MaSP, sp.TenSP, sp.LoaiSP, sp.GiaBan,
               COALESCE(tk.SoLuongTon, 0) AS SoLuongTon
        FROM dbo.SanPham AS sp
        ${stockJoin}
        ORDER BY sp.MaSP;
      `);

      res.json({
        ok: true,
        maCN,
        chiNhanh: chiNhanh.recordset,
        nhanVien: nhanVien.recordset,
        sanPham: sanPham.recordset,
        goiDichVu: goiDichVu.recordset,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // =====================================================================
  // DM-02 (KB-02, KT-03): Lập hóa đơn bán lẻ / mua gói / hỗn hợp
  // =====================================================================

  // POST /api/m4/lap-hoa-don
  // Body:
  // {
  //   maCN, maNVLap, hinhThucThanhToan,
  //   maHV (tùy chọn - nếu trống là khách lẻ/khách mới),
  //   hoTenHV, gioiTinh, ngaySinh, cccd, sdtHV, email (bắt buộc khi mua gói & không có maHV),
  //   dong: [{ loai: 'SP'|'GOI', maSP|maGoi, soLuong }]
  // }
  router.post('/lap-hoa-don', async (req, res) => {
    try {
      const body = req.body || {};
      const maCN = asInt(body.maCN, 'maCN');
      const maNVLap = asInt(body.maNVLap, 'maNVLap');
      if (maCN < 1 || maNVLap < 1) {
        throw new Error('maCN và maNVLap phải là số nguyên dương.');
      }

      const hinhThucThanhToan =
        typeof body.hinhThucThanhToan === 'string' && body.hinhThucThanhToan.trim()
          ? body.hinhThucThanhToan.trim()
          : 'Tiền mặt';
      if (!HINH_THUC_THANH_TOAN.includes(hinhThucThanhToan)) {
        throw new Error('hinhThucThanhToan phải là Tiền mặt, VNPay hoặc Thẻ.');
      }

      const maHV = asOptionalInt(body.maHV, 'maHV');

      if (!Array.isArray(body.dong) || body.dong.length === 0) {
        throw new Error('Hóa đơn phải có ít nhất một dòng sản phẩm hoặc gói dịch vụ.');
      }
      if (body.dong.length > 100) {
        throw new Error('Hóa đơn tối đa 100 dòng.');
      }

      const dong = new sql.Table('dbo.tvp_DongHoaDon');
      dong.columns.add('STT', sql.SmallInt, { nullable: false });
      dong.columns.add('MaSP', sql.Int, { nullable: true });
      dong.columns.add('MaGoi', sql.Int, { nullable: true });
      dong.columns.add('SoLuong', sql.Int, { nullable: false });

      let coGoi = false;
      body.dong.forEach((line, idx) => {
        const soThuTu = idx + 1;
        const soLuong = asInt(line?.soLuong, `soLuong dòng ${soThuTu}`);
        if (soLuong <= 0) {
          throw new Error(`soLuong dòng ${soThuTu} phải lớn hơn 0.`);
        }

        const loai = String(line?.loai || '').trim().toUpperCase();
        const coMaSP = line?.maSP !== undefined && line?.maSP !== null && String(line.maSP).trim() !== '';
        const coMaGoi = line?.maGoi !== undefined && line?.maGoi !== null && String(line.maGoi).trim() !== '';

        let maSP = null;
        let maGoi = null;
        if (loai === 'SP' || (!loai && coMaSP && !coMaGoi)) {
          if (!coMaSP) throw new Error(`Dòng ${soThuTu} thiếu maSP.`);
          maSP = asInt(line.maSP, `maSP dòng ${soThuTu}`);
          if (maSP < 1) throw new Error(`maSP dòng ${soThuTu} phải là số nguyên dương.`);
        } else if (loai === 'GOI' || (!loai && coMaGoi && !coMaSP)) {
          if (!coMaGoi) throw new Error(`Dòng ${soThuTu} thiếu maGoi.`);
          maGoi = asInt(line.maGoi, `maGoi dòng ${soThuTu}`);
          if (maGoi < 1) throw new Error(`maGoi dòng ${soThuTu} phải là số nguyên dương.`);
          if (soLuong !== 1) {
            throw new Error(`Dòng gói ${soThuTu}: số lượng gói phải bằng 1.`);
          }
          coGoi = true;
        } else {
          throw new Error(`Dòng ${soThuTu}: chỉ chọn sản phẩm (SP) hoặc gói dịch vụ (GOI).`);
        }

        dong.rows.add(soThuTu, maSP, maGoi, soLuong);
      });

      // Thông tin khách mới chỉ bắt buộc khi mua gói và chưa có MaHV.
      let hoTenHV = asTextOrNull(body.hoTenHV, 100, 'hoTenHV');
      let gioiTinh = asTextOrNull(body.gioiTinh, 4, 'gioiTinh');
      let ngaySinh = null;
      let cccd = asCCCDOrNull(body.cccd, 'cccd');
      let sdtHV = asPhoneOrNull(body.sdtHV, 'sdtHV');
      let email = asEmailOrNull(body.email, 'email');

      if (maHV === null && coGoi) {
        if (!hoTenHV) throw new Error('Mua gói dịch vụ cần nhập họ tên khách hàng.');
        if (!gioiTinh) throw new Error('Mua gói dịch vụ cần chọn giới tính.');
        if (!['Nam', 'Nữ', 'Khác'].includes(gioiTinh)) {
          throw new Error('gioiTinh phải là Nam, Nữ hoặc Khác.');
        }
        if (body.ngaySinh === undefined || body.ngaySinh === null || String(body.ngaySinh).trim() === '') {
          throw new Error('Mua gói dịch vụ cần nhập ngày sinh.');
        }
        ngaySinh = asDateStr(String(body.ngaySinh).trim(), 'ngaySinh');
        const today = new Date().toISOString().slice(0, 10);
        if (ngaySinh > today) {
          throw new Error('ngaySinh không được lớn hơn ngày hiện tại.');
        }
        if (!cccd) throw new Error('Mua gói dịch vụ cần nhập CCCD (12 chữ số).');
        if (!sdtHV) throw new Error('Mua gói dịch vụ cần nhập số điện thoại (10 chữ số).');
      } else if (maHV === null) {
        // Bán lẻ khách vãng lai: không dùng thông tin khách mới.
        hoTenHV = null;
        gioiTinh = null;
        ngaySinh = null;
        cccd = null;
        sdtHV = null;
        email = null;
      } else {
        // Đã có hội viên: bỏ qua thông tin khách mới nếu form có nhập.
        hoTenHV = null;
        gioiTinh = null;
        ngaySinh = null;
        cccd = null;
        sdtHV = null;
        email = null;
      }

      const pool = await getPool();
      const request = pool
        .request()
        .input('MaNVLap', sql.Int, maNVLap)
        .input('MaCN', sql.Int, maCN)
        .input('Dong', sql.TVP, dong)
        .input('HinhThucThanhToan', sql.NVarChar(20), hinhThucThanhToan)
        .input('ThanhToanThanhCong', sql.Bit, 1)
        .input('MaHV', sql.Int, maHV)
        .input('HoTenHV', sql.NVarChar(100), hoTenHV)
        .input('GioiTinh', sql.NVarChar(4), gioiTinh)
        .input('NgaySinh', sql.Date, ngaySinh)
        .input('CCCD', sql.VarChar(12), cccd)
        .input('SDTHV', sql.VarChar(10), sdtHV)
        .input('Email', sql.VarChar(100), email)
        .output('MaHD', sql.Int)
        .output('TongTienHang', sql.Decimal(18, 0))
        .output('GiamGia', sql.Decimal(18, 0))
        .output('SoTienThanhToan', sql.Decimal(18, 0));

      const result = await request.execute('dbo.usp_ThanhToan_HoaDon');
      const maHD = result.output.MaHD;
      if (result.returnValue === 1 || !maHD) {
        throw new Error('Thanh toán không thành công, không có hóa đơn nào được tạo.');
      }

      const hoaDon = await pool
        .request()
        .input('MaHD', sql.Int, maHD)
        .query(`
          SELECT hd.MaHD,
                 CONVERT(VARCHAR(10), hd.NgayLap, 23) AS NgayLap,
                 hd.MaCN,
                 cn.TenCN,
                 hd.MaNVLap,
                 nv.HoTen AS TenNV,
                 hd.MaHV,
                 hv.HoTenHV,
                 hv.DiemTichLuy,
                 ht.TenHang,
                 hd.GiamGia,
                 hd.HinhThucThanhToan,
                 so.SoDiem,
                 (SELECT ISNULL(SUM(CAST(ct.SoLuong AS DECIMAL(18,0)) * ct.DonGia), 0)
                    FROM dbo.ChiTietHoaDon AS ct
                   WHERE ct.MaHD = hd.MaHD) AS TongTienHang,
                 (SELECT ISNULL(SUM(CAST(ct.SoLuong AS DECIMAL(18,0)) * ct.DonGia), 0) - hd.GiamGia
                    FROM dbo.ChiTietHoaDon AS ct
                   WHERE ct.MaHD = hd.MaHD) AS SoTienThanhToan
          FROM dbo.HoaDon AS hd
          JOIN dbo.ChiNhanh AS cn ON cn.MaCN = hd.MaCN
          JOIN dbo.NhanVien AS nv ON nv.MaNV = hd.MaNVLap
          LEFT JOIN dbo.HoiVien AS hv ON hv.MaHV = hd.MaHV
          LEFT JOIN dbo.LichSuDiem AS so ON so.MaHD = hd.MaHD
          OUTER APPLY (
            SELECT TOP (1) h.TenHang
            FROM dbo.LichSuHang AS l
            JOIN dbo.HangThanhVien AS h ON h.MaHang = l.MaHang
            WHERE l.MaHV = hv.MaHV
            ORDER BY l.ThoiDiemHieuLuc DESC
          ) AS ht
          WHERE hd.MaHD = @MaHD;
        `);

      const chiTiet = await pool
        .request()
        .input('MaHD', sql.Int, maHD)
        .query(`
          SELECT ct.STT,
                 CASE WHEN ctsp.MaSP IS NOT NULL THEN N'SP' ELSE N'GOI' END AS Loai,
                 COALESCE(ctsp.MaSP, ctgoi.MaGoi) AS MaHang,
                 COALESCE(sp.TenSP, gd.TenGoi) AS TenHang,
                 ct.SoLuong,
                 ct.DonGia,
                 CAST(ct.SoLuong AS DECIMAL(18,0)) * ct.DonGia AS ThanhTien
          FROM dbo.ChiTietHoaDon AS ct
          LEFT JOIN dbo.ChiTietHoaDonSP AS ctsp
            ON ctsp.MaHD = ct.MaHD AND ctsp.STT = ct.STT
          LEFT JOIN dbo.ChiTietHoaDonGoi AS ctgoi
            ON ctgoi.MaHD = ct.MaHD AND ctgoi.STT = ct.STT
          LEFT JOIN dbo.SanPham AS sp ON sp.MaSP = ctsp.MaSP
          LEFT JOIN dbo.GoiDichVu AS gd ON gd.MaGoi = ctgoi.MaGoi
          WHERE ct.MaHD = @MaHD
          ORDER BY ct.STT;
        `);

      const goiDaMua = await pool
        .request()
        .input('MaHD', sql.Int, maHD)
        .query(`
          SELECT g.MaGoiDM,
                 g.MaGoi,
                 gd.TenGoi,
                 gd.ThoiHan,
                 CONVERT(VARCHAR(10), g.NgayBatDau, 23) AS NgayBatDau,
                 CONVERT(VARCHAR(10), g.NgayHetHan, 23) AS NgayHetHan,
                 g.TrangThai
          FROM dbo.GoiDaMua AS g
          JOIN dbo.GoiDichVu AS gd ON gd.MaGoi = g.MaGoi
          WHERE g.MaHD = @MaHD
          ORDER BY g.MaGoiDM;
        `);

      const tonKhoSau = await pool
        .request()
        .input('MaHD', sql.Int, maHD)
        .input('MaCN', sql.Int, maCN)
        .query(`
          SELECT tk.MaSP, sp.TenSP, tk.MaCN, tk.SoLuongTon
          FROM dbo.TonKho AS tk
          JOIN dbo.SanPham AS sp ON sp.MaSP = tk.MaSP
          WHERE tk.MaCN = @MaCN
            AND tk.MaSP IN (
              SELECT ctsp.MaSP
              FROM dbo.ChiTietHoaDonSP AS ctsp
              WHERE ctsp.MaHD = @MaHD
            )
          ORDER BY tk.MaSP;
        `);

      const hdRow = hoaDon.recordset[0] || null;
      const soDiem = hdRow?.SoDiem ?? 0;
      const maHVMoi = hdRow?.MaHV ?? null;
      const laKhachMoi = !maHV && maHVMoi != null;

      res.json({
        ok: true,
        maHD,
        maHV: maHVMoi,
        maKhachMoi: laKhachMoi,
        tongTienHang: hdRow?.TongTienHang ?? result.output.TongTienHang,
        giamGia: hdRow?.GiamGia ?? result.output.GiamGia,
        soTienThanhToan: hdRow?.SoTienThanhToan ?? result.output.SoTienThanhToan,
        soDiem,
        hoaDon: hdRow,
        chiTiet: chiTiet.recordset,
        goiDaMua: goiDaMua.recordset,
        tonKhoSau: tonKhoSau.recordset,
        message:
          `Đã lập hóa đơn #${maHD}: ${Number(hdRow?.TongTienHang ?? result.output.TongTienHang ?? 0).toLocaleString('vi-VN')}đ` +
          (Number(hdRow?.GiamGia ?? result.output.GiamGia ?? 0) > 0
            ? `, giảm ${Number(hdRow?.GiamGia ?? result.output.GiamGia ?? 0).toLocaleString('vi-VN')}đ`
            : '') +
          `, thanh toán ${Number(hdRow?.SoTienThanhToan ?? result.output.SoTienThanhToan ?? 0).toLocaleString('vi-VN')}đ.` +
          (laKhachMoi ? ` Đã đăng ký hội viên mới #${maHVMoi}.` : '') +
          (soDiem > 0 ? ` Cộng ${soDiem} điểm.` : ''),
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // =====================================================================
  // DM-14 (KB-10, KT-03): Báo cáo doanh thu theo chi nhánh / kỳ
  // =====================================================================

  // GET /api/m4/bao-cao-doanh-thu?tuNgay=YYYY-MM-DD&denNgay=YYYY-MM-DD&capDo=THANG&maCN=1
  router.get('/bao-cao-doanh-thu', async (req, res) => {
    try {
      const tuNgay = asDateStr(req.query.tuNgay, 'tuNgay');
      const denNgay = asDateStr(req.query.denNgay, 'denNgay');
      if (tuNgay > denNgay) throw new Error('Khoảng thời gian không hợp lệ.');

      const capDo = String(req.query.capDo || 'THANG').trim().toUpperCase();
      if (!CAP_DO_BAO_CAO.includes(capDo)) {
        throw new Error('capDo phải là NGAY, THANG, QUY hoặc NAM.');
      }
      const maCN = asOptionalInt(req.query.maCN, 'maCN');

      const pool = await getPool();
      const request = pool
        .request()
        .input('TuNgay', sql.Date, tuNgay)
        .input('DenNgay', sql.Date, denNgay)
        .input('CapDo', sql.NVarChar(10), capDo)
        .input('MaCN', sql.Int, maCN);

      const result = await request.execute('dbo.usp_BaoCao_DoanhThu');
      const rows = (result.recordset || []).map((r) => ({
        ...r,
        KyBaoCao:
          r.KyBaoCao instanceof Date
            ? r.KyBaoCao.toISOString().slice(0, 10)
            : r.KyBaoCao,
      }));
      const tongDoanhThu = rows.reduce((sum, r) => sum + Number(r.TongDoanhThu || 0), 0);
      const tongHoaDon = rows.reduce((sum, r) => sum + Number(r.SoHoaDon || 0), 0);

      res.json({
        ok: true,
        params: { tuNgay, denNgay, capDo, maCN },
        rows,
        tongDoanhThu,
        tongHoaDon,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // GET /api/m4/bao-cao-ty-le-lap-day?tuNgay=YYYY-MM-DD&denNgay=YYYY-MM-DD&maCN=1
  router.get('/bao-cao-ty-le-lap-day', async (req, res) => {
    try {
      const tuNgay = asDateStr(req.query.tuNgay, 'tuNgay');
      const denNgay = asDateStr(req.query.denNgay, 'denNgay');
      if (tuNgay > denNgay) throw new Error('Khoảng thời gian không hợp lệ.');
      const maCN = asOptionalInt(req.query.maCN, 'maCN');

      const pool = await getPool();
      const request = pool
        .request()
        .input('TuNgay', sql.Date, tuNgay)
        .input('DenNgay', sql.Date, denNgay)
        .input('MaCN', sql.Int, maCN);

      const result = await request.execute('dbo.usp_BaoCao_TyLeLapDay');
      const rows = result.recordset || [];

      let caoNhat = null;
      for (const row of rows) {
        if (!caoNhat || Number(row.TyLeLapDay) > Number(caoNhat.TyLeLapDay)) {
          caoNhat = row;
        }
      }

      res.json({
        ok: true,
        params: { tuNgay, denNgay, maCN },
        rows,
        caoNhat,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  // GET /api/m4/doi-soat-doanh-thu?tuNgay=...&denNgay=...
  // Trả các (chi nhánh, ngày) có chênh lệch giữa HoaDon gốc và TongHopDoanhThuNgay.
  router.get('/doi-soat-doanh-thu', async (req, res) => {
    try {
      const tuNgay = asDateStr(req.query.tuNgay, 'tuNgay');
      const denNgay = asDateStr(req.query.denNgay, 'denNgay');
      if (tuNgay > denNgay) throw new Error('Khoảng thời gian không hợp lệ.');

      const pool = await getPool();
      const result = await pool
        .request()
        .input('TuNgay', sql.Date, tuNgay)
        .input('DenNgay', sql.Date, denNgay)
        .execute('dbo.usp_DoiSoat_DoanhThu');

      const rows = (result.recordset || []).map((r) => ({
        ...r,
        Ngay: r.Ngay instanceof Date ? r.Ngay.toISOString().slice(0, 10) : r.Ngay,
      }));
      res.json({
        ok: true,
        params: { tuNgay, denNgay },
        rows,
        khop: rows.length === 0,
        message: rows.length === 0
          ? `Không có chênh lệch doanh thu trong khoảng ${tuNgay} → ${denNgay}.`
          : `Phát hiện ${rows.length} dòng lệch giữa dữ liệu gốc và bảng tổng hợp.`,
      });
    } catch (err) {
      sendErr(res, err);
    }
  });

  return router;
};
