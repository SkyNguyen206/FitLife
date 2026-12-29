-- OWNER: Thao
/* =====================================================================
   20_test_sales.sql - FitLife Hub / GD2
   [OWNER: Thao] Kiem thu phan he San pham - Ton kho - Hoa don - Bao cao
   (cac doi tuong trong 02_programmability/20_procs_sales.sql).

     S1-S14 : usp_ThanhToan_HoaDon (thanh toan, validate, ton kho, goi, diem)
     P1-P7  : them / cap nhat / tra cuu / tim kiem san pham (RB-105, RB-112)
     T1-T3  : tra cuu, kiem tra, bao cao ton kho
     H1-H3  : tong tien, tra cuu hoa don, chi tiet hoa don
     B1-B4  : doanh thu, san pham ban chay, doi soat tong hop, ty le lap day [V3]

   Cach chay: sau khi deploy; sqlcmd -C -I -b -f 65001.
   Du lieu test dung ma am (-9001) va duoc ROLLBACK; rieng S9, S13 commit
   fixture roi tu xoa. Khong chay dong thoi voi demo hoac do hieu nang.
   ===================================================================== */
USE FitLifeHub;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
SET NOCOUNT ON;
GO

/* Proc tam thoi (tu dong xoa khi ket thuc phien) tao fixture chung cho cac ca test. */
CREATE PROCEDURE #M2_Prep
    @WithTienIch BIT = 1,
    @GiaSP DECIMAL(18,0) = 100000,
    @Ton INT = 10,
    @MaSP INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.ChiNhanh WHERE MaCN = -9001)
        INSERT dbo.ChiNhanh (MaCN, TenCN, DiaChi, SDT, GioMo, GioDong, SucChua, TrangThai)
        VALUES (-9001, N'CN Sales Test', N'Test', '0900009001', '06:00:00', '22:00:00', 100, N'Đang hoạt động');
    ELSE
        UPDATE dbo.ChiNhanh
        SET TenCN=N'CN Sales Test', DiaChi=N'Test', SDT='0900009001', GioMo='06:00:00', GioDong='22:00:00', SucChua=100, TrangThai=N'Đang hoạt động'
        WHERE MaCN = -9001;

    IF NOT EXISTS (SELECT 1 FROM dbo.NhanVien WHERE MaNV = -9001)
        INSERT dbo.NhanVien (MaNV, HoTen, SDT, LuongCoBan, TrangThai, ChucVu)
        VALUES (-9001, N'NV Sales Test', '0900009001', 10000000, N'Đang làm', N'Lễ tân');
    ELSE
        UPDATE dbo.NhanVien
        SET HoTen=N'NV Sales Test', SDT='0900009001', LuongCoBan=10000000, TrangThai=N'Đang làm', ChucVu=N'Lễ tân'
        WHERE MaNV = -9001;

    IF NOT EXISTS (SELECT 1 FROM dbo.LichSuCongTac WHERE MaNV = -9001 AND MaCN = -9001)
        INSERT dbo.LichSuCongTac (MaNV, MaCN, NgayBatDau, NgayKetThuc)
        VALUES (-9001, -9001, '2020-01-01', NULL);

    INSERT dbo.SanPham (TenSP, GiaBan, LoaiSP) VALUES (N'SP Sales Test', @GiaSP, N'Test');
    SET @MaSP = SCOPE_IDENTITY();
    INSERT dbo.TonKho (MaSP, MaCN, SoLuongTon) VALUES (@MaSP, -9001, @Ton);

    IF @WithTienIch = 1
    BEGIN
        INSERT dbo.TienIch (TenTI)
        SELECT DISTINCT dbo.fn_TienIchChoLoaiGoi(g.LoaiGoi)
        FROM dbo.GoiDichVu AS g
        WHERE dbo.fn_TienIchChoLoaiGoi(g.LoaiGoi) IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM dbo.TienIch AS t
                          WHERE t.TenTI = dbo.fn_TienIchChoLoaiGoi(g.LoaiGoi));
        INSERT dbo.ChiNhanh_TienIch (MaCN, MaTI)
        SELECT -9001, t.MaTI FROM dbo.TienIch AS t
        WHERE NOT EXISTS (SELECT 1 FROM dbo.ChiNhanh_TienIch AS ct
                          WHERE ct.MaCN = -9001 AND ct.MaTI = t.MaTI);
    END;
END;
GO

CREATE PROCEDURE #M2_Cleanup @MaSP INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @HasTrg BIT = CASE WHEN OBJECT_ID(N'dbo.TRG_LichSuCongTac_KhoangCongTac', N'TR') IS NOT NULL THEN 1 ELSE 0 END;
    BEGIN TRY
        -- Chỉ xóa dữ liệu của chi nhánh/nhân viên test (mã âm)
        DELETE ct FROM dbo.ChiTietHoaDonSP ct JOIN dbo.HoaDon h ON h.MaHD = ct.MaHD WHERE h.MaCN = -9001;
        DELETE ct FROM dbo.ChiTietHoaDon ct JOIN dbo.HoaDon h ON h.MaHD = ct.MaHD WHERE h.MaCN = -9001;
        DELETE dbo.HoaDon WHERE MaCN = -9001;
        DELETE dbo.TongHopDoanhThuNgay WHERE MaCN = -9001;
        DELETE dbo.TonKho WHERE MaCN = -9001 OR MaSP = @MaSP;
        DELETE dbo.SanPham WHERE MaSP = @MaSP OR TenSP = N'SP Sales Test';
        IF @HasTrg = 1
            DISABLE TRIGGER dbo.TRG_LichSuCongTac_KhoangCongTac ON dbo.LichSuCongTac;
        DELETE dbo.LichSuCongTac WHERE MaNV = -9001;
        IF @HasTrg = 1
            ENABLE TRIGGER dbo.TRG_LichSuCongTac_KhoangCongTac ON dbo.LichSuCongTac;
        DELETE dbo.NhanVien WHERE MaNV = -9001;
        DELETE dbo.ChiNhanh WHERE MaCN = -9001;
    END TRY
    BEGIN CATCH
        IF @HasTrg = 1
            ENABLE TRIGGER dbo.TRG_LichSuCongTac_KhoangCongTac ON dbo.LichSuCongTac;
        THROW;
    END CATCH;
END;
GO

DECLARE @Pass INT = 0, @Fail INT = 0, @Known INT = 0;
DECLARE @Err INT, @MaSP INT, @MaHD INT, @Tong DECIMAL(18,0), @GG DECIMAL(18,0), @TT DECIMAL(18,0);
DECLARE @Dong dbo.tvp_DongHoaDon;
DECLARE @GoiGym INT = (SELECT TOP (1) MaGoi FROM dbo.GoiDichVu WHERE LoaiGoi = N'Gym');
DECLARE @ThoiHanGym TINYINT = (SELECT ThoiHan FROM dbo.GoiDichVu WHERE MaGoi = @GoiGym);
DECLARE @HangSIL INT = (SELECT MaHang FROM dbo.HangThanhVien WHERE TenHang = N'Silver');
DECLARE @HangGLD INT = (SELECT MaHang FROM dbo.HangThanhVien WHERE TenHang = N'Gold');

/* ---------------------------------------------------------------------
   S1) @ThanhToanThanhCong = 0 → RETURN 1, không ghi hóa đơn, không trừ kho
       [CAN XAC NHAN] OUTPUT không được gán (giữ NULL) – mã gốc giữ nguyên.
   --------------------------------------------------------------------- */
PRINT N'== [S1] Thanh toan that bai (RETURN 1, khong ghi) ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 1, 100000, 10, @MaSP OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 2);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 0, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00',
         @MaHD OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    IF EXISTS (SELECT 1 FROM dbo.HoaDon WHERE MaCN = -9001)
        RAISERROR(N'FAIL: khong duoc lap HoaDon.', 16, 1);
    IF (SELECT SoLuongTon FROM dbo.TonKho WHERE MaSP = @MaSP AND MaCN = -9001) <> 10
        RAISERROR(N'FAIL: khong duoc tru TonKho.', 16, 1);
    IF @MaHD IS NOT NULL OR @Tong IS NOT NULL OR @GG IS NOT NULL OR @TT IS NOT NULL
    BEGIN
        SET @Known += 1;
        PRINT N'  [CAN XAC NHAN] S1: OUTPUT duoc gan (ma goc khong gan khi @ThanhToanThanhCong = 0)';
    END;
    SET @Pass += 1; PRINT N'  PASS: S1';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] S1: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

/* ---------------------------------------------------------------------
   S2..S7) Cac case validate -> 50017 / 50018
   --------------------------------------------------------------------- */
PRINT N'== [S2] Dong rong -> 50017 ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 1, 100000, 10, @MaSP OUTPUT;
    DELETE @Dong;
    BEGIN TRY
        EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
             NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00';
        RAISERROR(N'FAIL: mong doi 50017.', 16, 1);
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
        IF @Err <> 50017 RAISERROR(N'FAIL: mong 50017, nhan %d.', 16, 1, @Err);
    END CATCH;
    SET @Pass += 1; PRINT N'  PASS: S2';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] S2: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [S3] Dong khong hop le (SoLuong <= 0 / ca MaSP va MaGoi / MaGoi SoLuong <> 1) -> 50017 ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 1, 100000, 10, @MaSP OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, NULL, NULL, 0);
    BEGIN TRY
        EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
             NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00';
        RAISERROR(N'FAIL: mong doi 50017 (SoLuong = 0).', 16, 1);
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
        IF @Err <> 50017 RAISERROR(N'FAIL: mong 50017, nhan %d.', 16, 1, @Err);
    END CATCH;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, @GoiGym, 1);
    BEGIN TRY
        EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
             NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00';
        RAISERROR(N'FAIL: mong doi 50017 (ca MaSP va MaGoi).', 16, 1);
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
        IF @Err <> 50017 RAISERROR(N'FAIL: mong 50017, nhan %d.', 16, 1, @Err);
    END CATCH;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, NULL, @GoiGym, 2);
    BEGIN TRY
        EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
             NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00';
        RAISERROR(N'FAIL: mong doi 50017 (MaGoi SoLuong = 2).', 16, 1);
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
        IF @Err <> 50017 RAISERROR(N'FAIL: mong 50017, nhan %d.', 16, 1, @Err);
    END CATCH;
    SET @Pass += 1; PRINT N'  PASS: S3';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] S3: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [S4] Hinh thuc thanh toan sai -> 50017 ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 1, 100000, 10, @MaSP OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 1);
    BEGIN TRY
        EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Chuyển khoản', 1, NULL,
             NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00';
        RAISERROR(N'FAIL: mong doi 50017.', 16, 1);
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
        IF @Err <> 50017 RAISERROR(N'FAIL: mong 50017, nhan %d.', 16, 1, @Err);
    END CATCH;
    SET @Pass += 1; PRINT N'  PASS: S4';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] S4: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [S5] Mua goi nhung khong co thong tin HV -> 50017 ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 1, 100000, 10, @MaSP OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, NULL, @GoiGym, 1);
    BEGIN TRY
        EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
             NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00';
        RAISERROR(N'FAIL: mong doi 50017.', 16, 1);
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
        IF @Err <> 50017 RAISERROR(N'FAIL: mong 50017, nhan %d.', 16, 1, @Err);
    END CATCH;
    SET @Pass += 1; PRINT N'  PASS: S5';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] S5: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [S6] Hai goi cung LoaiGoi trong 1 hoa don -> tao 2 GoiDaMua ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 1, 100000, 10, @MaSP OUTPUT;
    INSERT dbo.HoiVien (HoTenHV, GioiTinh, NgaySinh, CCCD, SDTHV, NgayDangKy, DiemTichLuy)
    VALUES (N'HV S6', N'Nam', '1990-01-01', '000000002106', '0900002106', '2020-01-01', 0);
    DECLARE @HV_S6 INT = SCOPE_IDENTITY();
    INSERT dbo.LichSuHang (MaHV, ThoiDiemHieuLuc, MaHang)
    VALUES (@HV_S6, '2020-01-01T00:00:00', @HangSIL);
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong)
    VALUES (1, NULL, @GoiGym, 1), (2, NULL, @GoiGym, 1);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, @HV_S6,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00',
         @MaHD OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    IF (SELECT COUNT(*) FROM dbo.GoiDaMua WHERE MaHD = @MaHD) <> 2
        RAISERROR(N'FAIL: phai co 2 GoiDaMua.', 16, 1);
    IF NOT EXISTS (SELECT 1 FROM dbo.TongHopDoanhThuNgay
                   WHERE MaCN = -9001 AND Ngay = '2026-06-01' AND SoHoaDon = 1 AND TongDoanhThu = @TT)
        RAISERROR(N'FAIL: bang tong hop doanh thu khong khop.', 16, 1);
    SET @Pass += 1; PRINT N'  PASS: S6';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] S6: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [S7] NV lap khong hop le -> 50018 ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 1, 100000, 10, @MaSP OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 1);
    BEGIN TRY
        EXEC dbo.usp_ThanhToan_HoaDon -9002, -9001, @Dong, N'Tiền mặt', 1, NULL,
             NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00';
        RAISERROR(N'FAIL: mong doi 50018 (MaNV sai).', 16, 1);
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
        IF @Err <> 50018 RAISERROR(N'FAIL: mong 50018, nhan %d.', 16, 1, @Err);
    END CATCH;
    -- usp_ThanhToan_HoaDon rollback cả transaction ngoài nên phải tạo lại fixture
    IF @@TRANCOUNT = 0 BEGIN TRAN;
    EXEC #M2_Prep 1, 100000, 10, @MaSP OUTPUT;
    BEGIN TRY
        EXEC dbo.usp_ThanhToan_HoaDon -9001, -9002, @Dong, N'Tiền mặt', 1, NULL,
             NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00';
        RAISERROR(N'FAIL: mong doi 50018 (MaCN sai).', 16, 1);
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
        IF @Err <> 50018 RAISERROR(N'FAIL: mong 50018, nhan %d.', 16, 1, @Err);
    END CATCH;
    SET @Pass += 1; PRINT N'  PASS: S7';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] S7: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

/* ---------------------------------------------------------------------
   S8) Khach vang lai mua 2 SP don gia 100.000 -> Tong 200.000, GiamGia 0,
       TonKho tru 2, khong tao GoiDaMua / LichSuDiem.
   --------------------------------------------------------------------- */
PRINT N'== [S8] Ban le khach vang lai ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 1, 100000, 10, @MaSP OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 2);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00',
         @MaHD OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    IF @MaHD IS NULL OR @Tong <> 200000 OR @GG <> 0 OR @TT <> 200000
        RAISERROR(N'FAIL: tong tien/giam gia khong dung.', 16, 1);
    IF NOT EXISTS (SELECT 1 FROM dbo.ChiTietHoaDonSP WHERE MaHD = @MaHD AND STT = 1 AND MaSP = @MaSP)
        RAISERROR(N'FAIL: thieu ChiTietHoaDonSP.', 16, 1);
    IF (SELECT SoLuongTon FROM dbo.TonKho WHERE MaSP = @MaSP AND MaCN = -9001) <> 8
        RAISERROR(N'FAIL: TonKho phai con 8.', 16, 1);
    IF EXISTS (SELECT 1 FROM dbo.GoiDaMua WHERE MaHD = @MaHD)
        RAISERROR(N'FAIL: khach vang lai khong duoc tao GoiDaMua.', 16, 1);
    SET @Pass += 1; PRINT N'  PASS: S8';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] S8: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

/* ---------------------------------------------------------------------
   S9) Ton kho khong du -> 50006, rollback ca HoaDon va TonKho
   --------------------------------------------------------------------- */
PRINT N'== [S9] Ton kho khong du -> 50006 + rollback ==';
BEGIN TRY
    -- Không bọc BEGIN TRAN: fixture được commit để kiểm chứng rollback của procedure
    EXEC #M2_Prep 0, 100000, 3, @MaSP OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 4);
    SET @Err = 0;
    BEGIN TRY
        EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
             NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00';
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 50006 RAISERROR(N'FAIL: mong 50006, nhan %d.', 16, 1, @Err);
    IF EXISTS (SELECT 1 FROM dbo.HoaDon WHERE MaCN = -9001)
        RAISERROR(N'FAIL: HoaDon phai bi rollback.', 16, 1);
    IF NOT EXISTS (SELECT 1 FROM dbo.TonKho WHERE MaSP = @MaSP AND MaCN = -9001 AND SoLuongTon = 3)
        RAISERROR(N'FAIL: TonKho phai giu nguyen 3.', 16, 1);
    SET @Pass += 1; PRINT N'  PASS: S9';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] S9: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;
EXEC #M2_Cleanup @MaSP;

/* ---------------------------------------------------------------------
   S10) Hoa vien cu mua goi Gym -> GoiDaMua co NgayHetHan dung, quyen vao cong = 1
   --------------------------------------------------------------------- */
PRINT N'== [S10] HV cu mua goi Gym ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 1, 100000, 10, @MaSP OUTPUT;
    INSERT dbo.HoiVien (HoTenHV, GioiTinh, NgaySinh, CCCD, SDTHV, NgayDangKy, DiemTichLuy)
    VALUES (N'HV S10', N'Nam', '1990-01-01', '000000002101', '0900002101', '2020-01-01', 0);
    DECLARE @HV_S10 INT = SCOPE_IDENTITY();
    INSERT dbo.LichSuHang (MaHV, ThoiDiemHieuLuc, MaHang)
    VALUES (@HV_S10, '2020-01-01T00:00:00', @HangSIL);
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, NULL, @GoiGym, 1);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'VNPay', 1, @HV_S10,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00',
         @MaHD OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    IF NOT EXISTS (SELECT 1 FROM dbo.GoiDaMua
                   WHERE MaHD = @MaHD AND MaHV = @HV_S10 AND MaGoi = @GoiGym
                     AND NgayBatDau = '2026-06-01'
                     AND NgayHetHan = DATEADD(MONTH, @ThoiHanGym, '2026-06-01')
                     AND TrangThai = N'Còn hiệu lực')
        RAISERROR(N'FAIL: GoiDaMua sai ngay/ma/trang thai.', 16, 1);
    IF dbo.fn_CoGoiHieuLuc(@HV_S10, '2026-06-01') <> 1
        RAISERROR(N'FAIL: fn_CoGoiHieuLuc phai = 1.', 16, 1);
    IF (SELECT COUNT(*) FROM dbo.HoiVien WHERE MaHV = @HV_S10) <> 1
        RAISERROR(N'FAIL: khong duoc tao them hồ sơ HV.', 16, 1);
    SET @Pass += 1; PRINT N'  PASS: S10';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] S10: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

/* ---------------------------------------------------------------------
   S11) Khach moi mua goi -> usp_DangKy_HV tao ho so + hang Silver + GoiDaMua
   --------------------------------------------------------------------- */
PRINT N'== [S11] Khach moi mua goi (tu dong dang ky HV) ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 1, 100000, 10, @MaSP OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, NULL, @GoiGym, 1);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Thẻ', 1, NULL,
         N'Khach Moi', N'Nam', '1992-02-02', '000000002111', '0900002111', NULL,
         '2026-06-01T00:00:00', @MaHD OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    DECLARE @HV_S11 INT = (SELECT MaHV FROM dbo.HoaDon WHERE MaHD = @MaHD);
    IF @HV_S11 IS NULL
        RAISERROR(N'FAIL: HoaDon phai gan MaHV moi dang ky.', 16, 1);
    DECLARE @Diem_S11 INT = (SELECT GiaBan / 100000 FROM dbo.GoiDichVu WHERE MaGoi = @GoiGym);
    IF NOT EXISTS (SELECT 1 FROM dbo.HoiVien WHERE MaHV = @HV_S11 AND SDTHV = '0900002111' AND DiemTichLuy = @Diem_S11)
        RAISERROR(N'FAIL: thieu ho so HV moi hoac sai diem tich luy.', 16, 1);
    IF NOT EXISTS (SELECT 1 FROM dbo.LichSuHang WHERE MaHV = @HV_S11 AND MaHang = @HangSIL)
        RAISERROR(N'FAIL: thieu LichSuHang Silver.', 16, 1);
    IF NOT EXISTS (SELECT 1 FROM dbo.LichSuDiem WHERE MaHD = @MaHD AND MaHV = @HV_S11 AND SoDiem = @Diem_S11)
        RAISERROR(N'FAIL: thieu LichSuDiem tuong ung hoa don.', 16, 1);
    IF NOT EXISTS (SELECT 1 FROM dbo.GoiDaMua WHERE MaHD = @MaHD AND MaHV = @HV_S11)
        RAISERROR(N'FAIL: thieu GoiDaMua.', 16, 1);
    SET @Pass += 1; PRINT N'  PASS: S11';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] S11: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

/* ---------------------------------------------------------------------
   S12) HV hang Gold (5%) mua SP 100.000 -> GiamGia 5.000, thanh toan 95.000,
        ghi 1 diem.
   --------------------------------------------------------------------- */
PRINT N'== [S12] HV GLD giam 5% + ghi 1 diem ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 1, 100000, 10, @MaSP OUTPUT;
    INSERT dbo.HoiVien (HoTenHV, GioiTinh, NgaySinh, CCCD, SDTHV, NgayDangKy, DiemTichLuy)
    VALUES (N'HV S12', N'Nam', '1990-01-01', '000000002121', '0900002121', '2020-01-01', 200);
    DECLARE @HV_S12 INT = SCOPE_IDENTITY();
    INSERT dbo.LichSuHang (MaHV, ThoiDiemHieuLuc, MaHang)
    VALUES (@HV_S12, '2020-01-01T00:00:00', @HangSIL),
           (@HV_S12, '2025-01-01T00:00:00', @HangGLD);
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 1);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, @HV_S12,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00',
         @MaHD OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    IF @Tong <> 100000 OR @GG <> 5000 OR @TT <> 95000
        RAISERROR(N'FAIL: Tong/GG/TT phai = 100000/5000/95000.', 16, 1);
    IF (SELECT DiemTichLuy FROM dbo.HoiVien WHERE MaHV = @HV_S12) <> 201
        RAISERROR(N'FAIL: DiemTichLuy phai = 201.', 16, 1);
    IF NOT EXISTS (SELECT 1 FROM dbo.LichSuDiem WHERE MaHD = @MaHD AND SoDiem = 1 AND TrangThaiXet = N'Còn hạn')
        RAISERROR(N'FAIL: thieu LichSuDiem 1 diem.', 16, 1);
    SET @Pass += 1; PRINT N'  PASS: S12';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] S12: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

/* ---------------------------------------------------------------------
   S13) San pham khong ton tai -> 50017 + rollback
   --------------------------------------------------------------------- */
PRINT N'== [S13] SP khong ton tai (dong 2) -> 50017 + rollback ==';
BEGIN TRY
    -- Không bọc BEGIN TRAN: fixture được commit để kiểm chứng rollback của procedure
    EXEC #M2_Prep 0, 100000, 10, @MaSP OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 1), (2, -99999, NULL, 1);
    SET @Err = 0;
    BEGIN TRY
        EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
             NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00';
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 50017 RAISERROR(N'FAIL: mong 50017, nhan %d.', 16, 1, @Err);
    IF EXISTS (SELECT 1 FROM dbo.HoaDon WHERE MaCN = -9001)
        RAISERROR(N'FAIL: HoaDon phai bi rollback.', 16, 1);
    IF NOT EXISTS (SELECT 1 FROM dbo.TonKho WHERE MaSP = @MaSP AND MaCN = -9001 AND SoLuongTon = 10)
        RAISERROR(N'FAIL: TonKho phai giu nguyen 10.', 16, 1);
    SET @Pass += 1; PRINT N'  PASS: S13';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] S13: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;
EXEC #M2_Cleanup @MaSP;

/* ---------------------------------------------------------------------
   S14) HV cu mua SP < 100.000 → @SoDiem = 0, xac nhan duong COMMIT thanh cong cua luong co hoi vien.
   --------------------------------------------------------------------- */
PRINT N'== [S14] HV cu mua SP 50.000 (COMMIT thanh cong, 0 diem) ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 1, 50000, 10, @MaSP OUTPUT;
    INSERT dbo.HoiVien (HoTenHV, GioiTinh, NgaySinh, CCCD, SDTHV, NgayDangKy, DiemTichLuy)
    VALUES (N'HV S14', N'Nam', '1990-01-01', '000000002141', '0900002141', '2020-01-01', 0);
    DECLARE @HV_S14 INT = SCOPE_IDENTITY();
    INSERT dbo.LichSuHang (MaHV, ThoiDiemHieuLuc, MaHang)
    VALUES (@HV_S14, '2020-01-01T00:00:00', @HangSIL);
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 1);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, @HV_S14,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00',
         @MaHD OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    IF @MaHD IS NULL OR @Tong <> 50000 OR @GG <> 0 OR @TT <> 50000
        RAISERROR(N'FAIL: tong tien/giam gia khong dung.', 16, 1);
    IF (SELECT MaHV FROM dbo.HoaDon WHERE MaHD = @MaHD) <> @HV_S14
        RAISERROR(N'FAIL: HoaDon khong gan dung MaHV.', 16, 1);
    IF (SELECT SoLuongTon FROM dbo.TonKho WHERE MaSP = @MaSP AND MaCN = -9001) <> 9
        RAISERROR(N'FAIL: TonKho phai con 9.', 16, 1);
    IF EXISTS (SELECT 1 FROM dbo.LichSuDiem WHERE MaHD = @MaHD)
        RAISERROR(N'FAIL: duoi 100k khong duoc ghi LichSuDiem.', 16, 1);
    SET @Pass += 1; PRINT N'  PASS: S14';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] S14: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;


/* =====================================================================
   PHẦN 2: sản phẩm (P), tồn kho (T), hóa đơn (H), báo cáo (B)
   ===================================================================== */
DECLARE @SPB INT, @SPMoi INT, @HD1 INT, @HD2 INT, @HV INT, @HV2 INT, @Chuoi NVARCHAR(150);
DECLARE @DsSP TABLE (MaSP INT, TenSP NVARCHAR(150), LoaiSP NVARCHAR(30), GiaBan DECIMAL(15,0));
DECLARE @Ton TABLE (MaCN INT, MaSP INT, TenSP NVARCHAR(150), LoaiSP NVARCHAR(30), SoLuongTon INT, GiaBan DECIMAL(15,0));
DECLARE @Kt TABLE (MaCN INT, MaSP INT, SoLuongTon INT, SoLuongCanBan INT, DuHang INT);
DECLARE @BcTon TABLE (MaCN INT, MaSP INT, TenSP NVARCHAR(150), LoaiSP NVARCHAR(30), SoLuongTon INT, GiaBan DECIMAL(15,0), GiaTri DECIMAL(38,0));
DECLARE @TongHD TABLE (MaHD INT, TongTienHang DECIMAL(38,0), GiamGia DECIMAL(15,0), ThanhToan DECIMAL(38,0));
DECLARE @DsHD TABLE (MaHD INT, NgayLap DATE, MaNVLap INT, MaHV INT, MaCN INT, GiamGia DECIMAL(15,0), HinhThuc NVARCHAR(20), TongTienHang DECIMAL(38,0), ThanhToan DECIMAL(38,0));
DECLARE @CtHD TABLE (MaHD INT, STT SMALLINT, LoaiDong NVARCHAR(30), MaHang INT, TenHang NVARCHAR(200), SoLuong INT, DonGia DECIMAL(15,0), ThanhTien DECIMAL(38,0), ThoiGianLap DATETIME2(0));
DECLARE @Dt TABLE (MaCN INT, CapDo NVARCHAR(10), Ky DATE, SoHD INT, DoanhThu DECIMAL(38,0));
DECLARE @Bc TABLE (MaCN INT, MaSP INT, TenSP NVARCHAR(150), LoaiSP NVARCHAR(30), SoLuong INT, DoanhThu DECIMAL(38,0), Hang BIGINT);
DECLARE @Ds TABLE (MaCN INT, Ngay DATE, Goc DECIMAL(38,0), TongHop DECIMAL(38,0), SoHDGoc INT, SoHDTongHop INT);
DECLARE @Ld TABLE (MaCN INT, TenCN NVARCHAR(100), Gio TINYINT, SoHV INT, TyLe DECIMAL(9,2));

PRINT N'== [P1] Them san pham hop le ==';
BEGIN TRAN;
BEGIN TRY
    EXEC dbo.usp_Them_SanPham N'  ZZTEST Binh nuoc  ', N'ZZLoai', 75000, @SPMoi OUTPUT;
    IF NOT (EXISTS (SELECT 1 FROM dbo.SanPham WHERE MaSP = @SPMoi AND TenSP = N'ZZTEST Binh nuoc' AND LoaiSP = N'ZZLoai' AND GiaBan = 75000))
        RAISERROR(N'FAIL: san pham khong duoc luu dung (hoac chua cat khoang trang).', 16, 1);
    SET @Pass += 1; PRINT N'  PASS: P1';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] P1: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [P2] Them san pham du lieu sai -> 50020 ==';
BEGIN TRAN;
BEGIN TRY
    SET @Err = 0;
    BEGIN TRY
        EXEC dbo.usp_Them_SanPham N'   ', N'ZZLoai', 75000, @SPMoi OUTPUT;
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 50020 RAISERROR(N'FAIL: mong lỗi 50020, nhận %d.', 16, 1, @Err);
    SET @Err = 0;
    BEGIN TRY
        EXEC dbo.usp_Them_SanPham N'ZZTEST', N'', 75000, @SPMoi OUTPUT;
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 50020 RAISERROR(N'FAIL: mong lỗi 50020, nhận %d.', 16, 1, @Err);
    SET @Err = 0;
    BEGIN TRY
        EXEC dbo.usp_Them_SanPham N'ZZTEST', N'ZZLoai', 0, @SPMoi OUTPUT;
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 50020 RAISERROR(N'FAIL: mong lỗi 50020, nhận %d.', 16, 1, @Err);
    SET @Pass += 1; PRINT N'  PASS: P2';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] P2: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [P3] Cap nhat gia khong lam doi don gia hoa don cu (RB-105) ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 0, 100000, 10, @MaSP OUTPUT;
    -- Hai hóa đơn mẫu: 01/06 bán 3 SP A (300.000), 15/06 bán 1 SP B (50.000)
    INSERT dbo.SanPham (TenSP, GiaBan, LoaiSP) VALUES (N'SP Sales Test B', 50000, N'Test');
    SET @SPB = SCOPE_IDENTITY();
    INSERT dbo.TonKho (MaSP, MaCN, SoLuongTon) VALUES (@SPB, -9001, 1);
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 3);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T09:00:00',
         @HD1 OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @SPB, NULL, 1);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'VNPay', 1, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-15T10:00:00',
         @HD2 OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    EXEC dbo.usp_CapNhat_SanPham @MaSP, N'ZZTEST Doi ten', N'ZZLoai', 120000;
    IF NOT (EXISTS (SELECT 1 FROM dbo.SanPham WHERE MaSP = @MaSP AND TenSP = N'ZZTEST Doi ten' AND GiaBan = 120000))
        RAISERROR(N'FAIL: san pham chua duoc cap nhat.', 16, 1);
    IF NOT (EXISTS (SELECT 1 FROM dbo.ChiTietHoaDon WHERE MaHD = @HD1 AND STT = 1 AND DonGia = 100000))
        RAISERROR(N'FAIL: don gia hoa don cu bi thay doi.', 16, 1);
    SET @Pass += 1; PRINT N'  PASS: P3';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] P3: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [P4] Cap nhat san pham: khong ton tai -> 50022, gia am -> 50020 ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 0, 100000, 10, @MaSP OUTPUT;
    SET @Err = 0;
    BEGIN TRY
        EXEC dbo.usp_CapNhat_SanPham -99999, N'ZZTEST', N'ZZLoai', 1000;
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 50022 RAISERROR(N'FAIL: mong lỗi 50022, nhận %d.', 16, 1, @Err);
    SET @Err = 0;
    BEGIN TRY
        EXEC dbo.usp_CapNhat_SanPham @MaSP, N'ZZTEST', N'ZZLoai', -1;
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 50020 RAISERROR(N'FAIL: mong lỗi 50020, nhận %d.', 16, 1, @Err);
    SET @Pass += 1; PRINT N'  PASS: P4';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] P4: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [P5] Tra cuu danh sach va tim kiem san pham ==';
BEGIN TRAN;
BEGIN TRY
    EXEC dbo.usp_Them_SanPham N'ZZTEST Khan tap', N'ZZLoai', 30000, @SPMoi OUTPUT;
    DELETE @DsSP;
    INSERT @DsSP EXEC dbo.usp_TraCuu_DanhSachSanPham N'ZZLoai';
    IF NOT ((SELECT COUNT(*) FROM @DsSP) = 1 AND EXISTS (SELECT 1 FROM @DsSP WHERE MaSP = @SPMoi))
        RAISERROR(N'FAIL: loc theo loai san pham sai.', 16, 1);
    DELETE @DsSP;
    INSERT @DsSP EXEC dbo.usp_TimKiem_SanPham N'ZZTEST Khan';
    IF NOT (EXISTS (SELECT 1 FROM @DsSP WHERE MaSP = @SPMoi))
        RAISERROR(N'FAIL: tim theo ten khong ra.', 16, 1);
    SET @Chuoi = CONVERT(NVARCHAR(20), @SPMoi);
    DELETE @DsSP;
    INSERT @DsSP EXEC dbo.usp_TimKiem_SanPham @Chuoi;
    IF NOT (EXISTS (SELECT 1 FROM @DsSP WHERE MaSP = @SPMoi))
        RAISERROR(N'FAIL: tim theo ma khong ra.', 16, 1);
    SET @Err = 0;
    BEGIN TRY
        EXEC dbo.usp_TimKiem_SanPham N'   ';
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 50020 RAISERROR(N'FAIL: mong lỗi 50020, nhận %d.', 16, 1, @Err);
    SET @Pass += 1; PRINT N'  PASS: P5';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] P5: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [P6] Tra cuu gia ban (co / khong ton tai) ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 0, 100000, 10, @MaSP OUTPUT;
    DELETE @DsSP;
    INSERT @DsSP EXEC dbo.usp_TraCuu_GiaBanSanPham @MaSP;
    IF NOT (EXISTS (SELECT 1 FROM @DsSP WHERE MaSP = @MaSP AND GiaBan = 100000))
        RAISERROR(N'FAIL: gia ban tra ve sai.', 16, 1);
    SET @Err = 0;
    BEGIN TRY
        EXEC dbo.usp_TraCuu_GiaBanSanPham -99999;
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 50022 RAISERROR(N'FAIL: mong lỗi 50022, nhận %d.', 16, 1, @Err);
    SET @Pass += 1; PRINT N'  PASS: P6';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] P6: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [P7] Khong xoa duoc san pham da phat sinh giao dich (RB-112) ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 0, 100000, 10, @MaSP OUTPUT;
    -- Hai hóa đơn mẫu: 01/06 bán 3 SP A (300.000), 15/06 bán 1 SP B (50.000)
    INSERT dbo.SanPham (TenSP, GiaBan, LoaiSP) VALUES (N'SP Sales Test B', 50000, N'Test');
    SET @SPB = SCOPE_IDENTITY();
    INSERT dbo.TonKho (MaSP, MaCN, SoLuongTon) VALUES (@SPB, -9001, 1);
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 3);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T09:00:00',
         @HD1 OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @SPB, NULL, 1);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'VNPay', 1, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-15T10:00:00',
         @HD2 OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    DELETE dbo.TonKho WHERE MaSP = @MaSP;
    SET @Err = 0;
    BEGIN TRY
        DELETE dbo.SanPham WHERE MaSP = @MaSP;
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 547 RAISERROR(N'FAIL: mong lỗi 547, nhận %d.', 16, 1, @Err);
    SET @Pass += 1; PRINT N'  PASS: P7';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] P7: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [T1] Tra cuu ton kho theo chi nhanh va san pham ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 0, 100000, 10, @MaSP OUTPUT;
    DELETE @Ton;
    INSERT @Ton EXEC dbo.usp_TraCuu_TonKho -9001, @MaSP;
    IF NOT ((SELECT COUNT(*) FROM @Ton) = 1 AND EXISTS (SELECT 1 FROM @Ton WHERE MaSP = @MaSP AND SoLuongTon = 10))
        RAISERROR(N'FAIL: ton kho tra ve sai.', 16, 1);
    SET @Pass += 1; PRINT N'  PASS: T1';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] T1: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [T2] Kiem tra du hang / thieu hang / du lieu sai ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 0, 100000, 10, @MaSP OUTPUT;
    DELETE @Kt;
    INSERT @Kt EXEC dbo.usp_KiemTra_TonKho -9001, @MaSP, 10;
    IF NOT (EXISTS (SELECT 1 FROM @Kt WHERE DuHang = 1))
        RAISERROR(N'FAIL: ton 10 can 10 phai du hang.', 16, 1);
    DELETE @Kt;
    INSERT @Kt EXEC dbo.usp_KiemTra_TonKho -9001, @MaSP, 11;
    IF NOT (EXISTS (SELECT 1 FROM @Kt WHERE DuHang = 0))
        RAISERROR(N'FAIL: ton 10 can 11 phai thieu hang.', 16, 1);
    SET @Err = 0;
    BEGIN TRY
        EXEC dbo.usp_KiemTra_TonKho -9001, @MaSP, 0;
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 50020 RAISERROR(N'FAIL: mong lỗi 50020, nhận %d.', 16, 1, @Err);
    SET @Err = 0;
    BEGIN TRY
        EXEC dbo.usp_KiemTra_TonKho -9001, -99999, 1;
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 50006 RAISERROR(N'FAIL: mong lỗi 50006, nhận %d.', 16, 1, @Err);
    SET @Pass += 1; PRINT N'  PASS: T2';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] T2: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [T3] Bao cao ton kho: gia tri ton va loc hang con ton ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 0, 100000, 10, @MaSP OUTPUT;
    -- Hai hóa đơn mẫu: 01/06 bán 3 SP A (300.000), 15/06 bán 1 SP B (50.000)
    INSERT dbo.SanPham (TenSP, GiaBan, LoaiSP) VALUES (N'SP Sales Test B', 50000, N'Test');
    SET @SPB = SCOPE_IDENTITY();
    INSERT dbo.TonKho (MaSP, MaCN, SoLuongTon) VALUES (@SPB, -9001, 1);
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 3);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T09:00:00',
         @HD1 OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @SPB, NULL, 1);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'VNPay', 1, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-15T10:00:00',
         @HD2 OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    -- Sau 2 hóa đơn mẫu: A còn 7, B còn 0
    DELETE @BcTon;
    INSERT @BcTon EXEC dbo.usp_BaoCao_TonKho -9001, N'Test', 0;
    IF NOT ((SELECT COUNT(*) FROM @BcTon) = 2 AND EXISTS (SELECT 1 FROM @BcTon WHERE MaSP = @MaSP AND SoLuongTon = 7 AND GiaTri = 700000))
        RAISERROR(N'FAIL: bao cao ton kho sai.', 16, 1);
    DELETE @BcTon;
    INSERT @BcTon EXEC dbo.usp_BaoCao_TonKho -9001, N'Test', 1;
    IF NOT ((SELECT COUNT(*) FROM @BcTon) = 1 AND NOT EXISTS (SELECT 1 FROM @BcTon WHERE MaSP = @SPB))
        RAISERROR(N'FAIL: @ChiHienConTon = 1 phai an san pham het hang.', 16, 1);
    SET @Pass += 1; PRINT N'  PASS: T3';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] T3: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [H1] Tinh tong tien hoa don ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 0, 100000, 10, @MaSP OUTPUT;
    -- Hai hóa đơn mẫu: 01/06 bán 3 SP A (300.000), 15/06 bán 1 SP B (50.000)
    INSERT dbo.SanPham (TenSP, GiaBan, LoaiSP) VALUES (N'SP Sales Test B', 50000, N'Test');
    SET @SPB = SCOPE_IDENTITY();
    INSERT dbo.TonKho (MaSP, MaCN, SoLuongTon) VALUES (@SPB, -9001, 1);
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 3);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T09:00:00',
         @HD1 OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @SPB, NULL, 1);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'VNPay', 1, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-15T10:00:00',
         @HD2 OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    DELETE @TongHD;
    INSERT @TongHD EXEC dbo.usp_TinhTongTienHoaDon @HD1;
    IF NOT (EXISTS (SELECT 1 FROM @TongHD WHERE MaHD = @HD1 AND TongTienHang = 300000 AND GiamGia = 0 AND ThanhToan = 300000))
        RAISERROR(N'FAIL: tong tien hoa don sai.', 16, 1);
    SET @Err = 0;
    BEGIN TRY
        EXEC dbo.usp_TinhTongTienHoaDon -99999;
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 50022 RAISERROR(N'FAIL: mong lỗi 50022, nhận %d.', 16, 1, @Err);
    SET @Pass += 1; PRINT N'  PASS: H1';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] H1: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [H2] Tra cuu hoa don theo chi nhanh va khoang ngay ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 0, 100000, 10, @MaSP OUTPUT;
    -- Hai hóa đơn mẫu: 01/06 bán 3 SP A (300.000), 15/06 bán 1 SP B (50.000)
    INSERT dbo.SanPham (TenSP, GiaBan, LoaiSP) VALUES (N'SP Sales Test B', 50000, N'Test');
    SET @SPB = SCOPE_IDENTITY();
    INSERT dbo.TonKho (MaSP, MaCN, SoLuongTon) VALUES (@SPB, -9001, 1);
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 3);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T09:00:00',
         @HD1 OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @SPB, NULL, 1);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'VNPay', 1, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-15T10:00:00',
         @HD2 OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    DELETE @DsHD;
    INSERT @DsHD EXEC dbo.usp_TraCuu_HoaDon @MaCN = -9001;
    IF NOT ((SELECT COUNT(*) FROM @DsHD) = 2)
        RAISERROR(N'FAIL: phai co 2 hoa don cua chi nhanh test.', 16, 1);
    DELETE @DsHD;
    INSERT @DsHD EXEC dbo.usp_TraCuu_HoaDon @MaCN = -9001, @TuNgay = '2026-06-15', @DenNgay = '2026-06-15';
    IF NOT ((SELECT COUNT(*) FROM @DsHD) = 1 AND EXISTS (SELECT 1 FROM @DsHD WHERE MaHD = @HD2 AND TongTienHang = 50000))
        RAISERROR(N'FAIL: loc theo ngay sai.', 16, 1);
    SET @Err = 0;
    BEGIN TRY
        EXEC dbo.usp_TraCuu_HoaDon @TuNgay = '2026-06-30', @DenNgay = '2026-06-01';
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 50020 RAISERROR(N'FAIL: mong lỗi 50020, nhận %d.', 16, 1, @Err);
    SET @Pass += 1; PRINT N'  PASS: H2';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] H2: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [H3] Chi tiet hoa don hon hop (san pham + goi dich vu) ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 0, 100000, 10, @MaSP OUTPUT;
    INSERT dbo.HoiVien (HoTenHV, GioiTinh, NgaySinh, CCCD, SDTHV, NgayDangKy, DiemTichLuy)
    VALUES (N'HV H3', N'Nam', '1990-01-01', '000000002203', '0900002203', '2020-01-01', 0);
    SET @HV = SCOPE_IDENTITY();
    INSERT dbo.LichSuHang (MaHV, ThoiDiemHieuLuc, MaHang) VALUES (@HV, '2020-01-01T00:00:00', @HangSIL);
    -- Cần tiện ích phù hợp với gói Gym tại chi nhánh test
    EXEC #M2_Prep 1, 100000, 10, @SPMoi OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 1), (2, NULL, @GoiGym, 1);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Thẻ', 1, @HV,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-02T00:00:00',
         @MaHD OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    DELETE @CtHD;
    INSERT @CtHD EXEC dbo.usp_TraCuu_ChiTietHoaDon @MaHD;
    IF NOT ((SELECT COUNT(*) FROM @CtHD) = 2 AND (SELECT SUM(ThanhTien) FROM @CtHD) = @Tong)
        RAISERROR(N'FAIL: so dong hoac tong thanh tien sai.', 16, 1);
    IF NOT (EXISTS (SELECT 1 FROM @CtHD WHERE STT = 1 AND MaHang = @MaSP) AND EXISTS (SELECT 1 FROM @CtHD WHERE STT = 2 AND MaHang = @GoiGym))
        RAISERROR(N'FAIL: phan loai dong san pham/goi sai.', 16, 1);
    SET @Err = 0;
    BEGIN TRY
        EXEC dbo.usp_TraCuu_ChiTietHoaDon -99999;
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 50022 RAISERROR(N'FAIL: mong lỗi 50022, nhận %d.', 16, 1, @Err);
    SET @Pass += 1; PRINT N'  PASS: H3';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] H3: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [B1] Bao cao doanh thu theo ngay / thang / quy / nam ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 0, 100000, 10, @MaSP OUTPUT;
    -- Hai hóa đơn mẫu: 01/06 bán 3 SP A (300.000), 15/06 bán 1 SP B (50.000)
    INSERT dbo.SanPham (TenSP, GiaBan, LoaiSP) VALUES (N'SP Sales Test B', 50000, N'Test');
    SET @SPB = SCOPE_IDENTITY();
    INSERT dbo.TonKho (MaSP, MaCN, SoLuongTon) VALUES (@SPB, -9001, 1);
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 3);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T09:00:00',
         @HD1 OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @SPB, NULL, 1);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'VNPay', 1, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-15T10:00:00',
         @HD2 OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    DELETE @Dt;
    INSERT @Dt EXEC dbo.usp_BaoCao_DoanhThu '2026-06-01', '2026-06-30', N'NGAY', -9001;
    IF NOT ((SELECT COUNT(*) FROM @Dt) = 2 AND EXISTS (SELECT 1 FROM @Dt WHERE Ky = '2026-06-01' AND SoHD = 1 AND DoanhThu = 300000))
        RAISERROR(N'FAIL: doanh thu theo ngay sai.', 16, 1);
    DELETE @Dt;
    INSERT @Dt EXEC dbo.usp_BaoCao_DoanhThu '2026-06-01', '2026-06-30', N'THANG', -9001;
    IF NOT ((SELECT COUNT(*) FROM @Dt) = 1 AND EXISTS (SELECT 1 FROM @Dt WHERE Ky = '2026-06-01' AND SoHD = 2 AND DoanhThu = 350000))
        RAISERROR(N'FAIL: doanh thu cap THANG sai.', 16, 1);
    DELETE @Dt;
    INSERT @Dt EXEC dbo.usp_BaoCao_DoanhThu '2026-06-01', '2026-06-30', N'QUY', -9001;
    IF NOT ((SELECT COUNT(*) FROM @Dt) = 1 AND EXISTS (SELECT 1 FROM @Dt WHERE Ky = '2026-04-01' AND SoHD = 2 AND DoanhThu = 350000))
        RAISERROR(N'FAIL: doanh thu cap QUY sai.', 16, 1);
    DELETE @Dt;
    INSERT @Dt EXEC dbo.usp_BaoCao_DoanhThu '2026-06-01', '2026-06-30', N'NAM', -9001;
    IF NOT ((SELECT COUNT(*) FROM @Dt) = 1 AND EXISTS (SELECT 1 FROM @Dt WHERE Ky = '2026-01-01' AND SoHD = 2 AND DoanhThu = 350000))
        RAISERROR(N'FAIL: doanh thu cap NAM sai.', 16, 1);
    SET @Err = 0;
    BEGIN TRY
        EXEC dbo.usp_BaoCao_DoanhThu '2026-06-01', '2026-06-30', N'TUAN', -9001;
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 50020 RAISERROR(N'FAIL: mong lỗi 50020, nhận %d.', 16, 1, @Err);
    SET @Pass += 1; PRINT N'  PASS: B1';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] B1: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [B2] Thong ke san pham ban chay ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 0, 100000, 10, @MaSP OUTPUT;
    -- Hai hóa đơn mẫu: 01/06 bán 3 SP A (300.000), 15/06 bán 1 SP B (50.000)
    INSERT dbo.SanPham (TenSP, GiaBan, LoaiSP) VALUES (N'SP Sales Test B', 50000, N'Test');
    SET @SPB = SCOPE_IDENTITY();
    INSERT dbo.TonKho (MaSP, MaCN, SoLuongTon) VALUES (@SPB, -9001, 1);
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 3);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T09:00:00',
         @HD1 OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @SPB, NULL, 1);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'VNPay', 1, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-15T10:00:00',
         @HD2 OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    DELETE @Bc;
    INSERT @Bc EXEC dbo.usp_ThongKe_SanPhamBanChay '2026-06-01', '2026-06-30', -9001, 10;
    IF NOT ((SELECT COUNT(*) FROM @Bc) = 2 AND EXISTS (SELECT 1 FROM @Bc WHERE MaSP = @MaSP AND SoLuong = 3 AND DoanhThu = 300000 AND Hang = 1))
        RAISERROR(N'FAIL: xep hang ban chay sai.', 16, 1);
    DELETE @Bc;
    INSERT @Bc EXEC dbo.usp_ThongKe_SanPhamBanChay '2026-06-01', '2026-06-30', -9001, 1;
    IF NOT ((SELECT COUNT(*) FROM @Bc) = 1 AND EXISTS (SELECT 1 FROM @Bc WHERE MaSP = @MaSP))
        RAISERROR(N'FAIL: @TopN = 1 sai.', 16, 1);
    SET @Err = 0;
    BEGIN TRY
        EXEC dbo.usp_ThongKe_SanPhamBanChay '2026-06-01', '2026-06-30', -9001, 0;
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 50020 RAISERROR(N'FAIL: mong lỗi 50020, nhận %d.', 16, 1, @Err);
    SET @Pass += 1; PRINT N'  PASS: B2';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] B2: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [B3] Doi soat va nap lai bang tong hop doanh thu [V3] ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 0, 100000, 10, @MaSP OUTPUT;
    -- Hai hóa đơn mẫu: 01/06 bán 3 SP A (300.000), 15/06 bán 1 SP B (50.000)
    INSERT dbo.SanPham (TenSP, GiaBan, LoaiSP) VALUES (N'SP Sales Test B', 50000, N'Test');
    SET @SPB = SCOPE_IDENTITY();
    INSERT dbo.TonKho (MaSP, MaCN, SoLuongTon) VALUES (@SPB, -9001, 1);
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 3);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T09:00:00',
         @HD1 OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @SPB, NULL, 1);
    EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'VNPay', 1, NULL,
         NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-15T10:00:00',
         @HD2 OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
    DELETE @Ds;
    INSERT @Ds EXEC dbo.usp_DoiSoat_DoanhThu '2026-06-01', '2026-06-01';
    IF NOT (NOT EXISTS (SELECT 1 FROM @Ds WHERE MaCN = -9001))
        RAISERROR(N'FAIL: tong hop lech ngay sau khi thanh toan.', 16, 1);
    -- Cố ý làm lệch để chắc chắn đối soát phát hiện được
    UPDATE dbo.TongHopDoanhThuNgay SET TongDoanhThu = TongDoanhThu + 1 WHERE MaCN = -9001 AND Ngay = '2026-06-01';
    DELETE @Ds;
    INSERT @Ds EXEC dbo.usp_DoiSoat_DoanhThu '2026-06-01', '2026-06-01';
    IF NOT (EXISTS (SELECT 1 FROM @Ds WHERE MaCN = -9001 AND Goc = 300000 AND TongHop = 300001))
        RAISERROR(N'FAIL: doi soat khong phat hien lech.', 16, 1);
    EXEC dbo.usp_TongHop_DoanhThu '2026-06-01', '2026-06-01';
    DELETE @Ds;
    INSERT @Ds EXEC dbo.usp_DoiSoat_DoanhThu '2026-06-01', '2026-06-01';
    IF NOT (NOT EXISTS (SELECT 1 FROM @Ds WHERE MaCN = -9001))
        RAISERROR(N'FAIL: nap lai tong hop van con lech.', 16, 1);
    SET @Pass += 1; PRINT N'  PASS: B3';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] B3: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== [B4] Ty le lap day theo khung gio [V3] ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 0, 100000, 10, @MaSP OUTPUT;
    INSERT dbo.ThietBi (MaThietBi, TenThietBi, MaCN) VALUES ('TBSALE01', N'Cong test sales', -9001);
    INSERT dbo.HoiVien (HoTenHV, GioiTinh, NgaySinh, CCCD, SDTHV, NgayDangKy, DiemTichLuy)
    VALUES (N'HV B4a', N'Nam', '1990-01-01', '000000002204', '0900002204', '2020-01-01', 0);
    SET @HV = SCOPE_IDENTITY();
    INSERT dbo.HoiVien (HoTenHV, GioiTinh, NgaySinh, CCCD, SDTHV, NgayDangKy, DiemTichLuy)
    VALUES (N'HV B4b', N'Nam', '1990-01-01', '000000002205', '0900002205', '2020-01-01', 0);
    SET @HV2 = SCOPE_IDENTITY();
    -- A có mặt 08:15-09:30, B 08:50-09:00  => khung 8h: 2 người, khung 9h: 1 người
    INSERT dbo.CheckIn (MaHV, MaThietBi, MaCN, ThoiGianVao, ThoiGianRa)
    VALUES (@HV,  'TBSALE01', -9001, '2025-03-10T08:15:00', '2025-03-10T09:30:00'),
           (@HV2, 'TBSALE01', -9001, '2025-03-10T08:50:00', '2025-03-10T09:00:00');
    EXEC dbo.usp_Job_TongHopLapDay '2025-03-10', '2025-03-10';
    DELETE @Ld;
    INSERT @Ld EXEC dbo.usp_BaoCao_TyLeLapDay '2025-03-10', '2025-03-10', -9001;
    IF NOT ((SELECT COUNT(*) FROM @Ld) = 2 AND EXISTS (SELECT 1 FROM @Ld WHERE Gio = 8 AND SoHV = 2 AND TyLe = 2.00) AND EXISTS (SELECT 1 FROM @Ld WHERE Gio = 9 AND SoHV = 1 AND TyLe = 1.00))
        RAISERROR(N'FAIL: ty le lap day sai.', 16, 1);
    SET @Err = 0;
    BEGIN TRY
        EXEC dbo.usp_BaoCao_TyLeLapDay '2025-03-11', '2025-03-10', -9001;
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
    END CATCH;
    IF @Err <> 50020 RAISERROR(N'FAIL: mong lỗi 50020, nhận %d.', 16, 1, @Err);
    SET @Pass += 1; PRINT N'  PASS: B4';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] B4: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

PRINT N'== TONG KET SALES: PASS = ' + CAST(@Pass AS NVARCHAR(10))
      + N', FAIL = ' + CAST(@Fail AS NVARCHAR(10))
      + N', CAN XAC NHAN = ' + CAST(@Known AS NVARCHAR(10));
IF @Fail > 0
    RAISERROR(N'FAIL: co %d ca test sales that bai.', 16, 1, @Fail);
GO
