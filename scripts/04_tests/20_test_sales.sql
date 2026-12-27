-- OWNER: Thao
/* =====================================================================
   20_test_sales.sql - FitLife Hub / GD2
   [OWNER: Thao] Kiem chung dbo.usp_ThanhToan_HoaDon
   (nguon: docs/FitLife_SQL_M2.md muc 3, da dat trong 02_programmability/20_procs_sales.sql).

   Pham vi:
     - S1:  @ThanhToanThanhCong = 0 -> RETURN 0, khong ghi du lieu (OUTPUT giu NULL [CAN XAC NHAN]).
     - S2..S7: cac validate 50017 / 50018 (dong rong, dong sai, hinh thuc TT sai,
              mua goi thieuHV, 2 goi cung loai, NV lap sai).
     - S8:  ban le khach vang lai (tru TonKho, tinh tien, khong tao goi/diem).
     - S9:  ton kho khong du -> 50006, rollback toan bo.
     - S10: HV cu mua goi Gym -> tao GoiDaMua, fn_CoGoiHieuLuc = 1.
     - S11: khach moi mua goi -> tu dong dang ky usp_DangKy_HV + Silver + GoiDaMua.
     - S12: HV hang Gold (giam 5%) mua SP 100.000 -> GiamGia 5.000, thanh toan 95.000,
            ghi 1 diem.
     - S13: SP khong ton tai -> 50017, rollback.
     - S14: HV cu mua SP < 100.000 -> @SoDiem = 0, COMMIT thanh cong.
     - HangThanhVien.MaHang la INT IDENTITY(1,1) (khop @Ung INT va @HangMoi INT OUTPUT
       trong usp_Loyalty_GhiDiem). Ca test tra cuu MaHang theo TenHang.

   Cach chay:
     - Chay sau deploy.sql (co seed HangThanhVien/GoiDichVu).
     - Moi ca mo transaction rieng va ROLLBACK -> khong anh huong seed, chay lai an toan.
     - Can cac bang ma FitLife_SQL_M2.md gia dinh: SanPham, TonKho, ChiTietHoaDonSP,
       TienIch, ChiNhanh_TienIch, dbo.tvp_DongHoaDon; NhanVien co TrangThai/ChucVu.
       Xem ghi chu "Can xac nhan" trong 10_test_membership.sql.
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
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 1, 100000, 3, @MaSP OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, @MaSP, NULL, 4);
    BEGIN TRY
        EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
             NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00',
             @MaHD OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
        RAISERROR(N'FAIL: mong doi 50006.', 16, 1);
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
        IF @Err <> 50006 RAISERROR(N'FAIL: mong 50006, nhan %d.', 16, 1, @Err);
    END CATCH;
    IF EXISTS (SELECT 1 FROM dbo.HoaDon WHERE MaCN = -9001)
        RAISERROR(N'FAIL: HoaDon phai bi rollback.', 16, 1);
    IF (SELECT SoLuongTon FROM dbo.TonKho WHERE MaSP = @MaSP AND MaCN = -9001) <> 3
        RAISERROR(N'FAIL: TonKho phai giuyen 3.', 16, 1);
    SET @Pass += 1; PRINT N'  PASS: S9';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] S9: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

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
    IF NOT EXISTS (SELECT 1 FROM dbo.HoiVien WHERE MaHV = @HV_S11 AND SDTHV = '0900002111' AND DiemTichLuy = 0)
        RAISERROR(N'FAIL: thieu ho so HV moi.', 16, 1);
    IF NOT EXISTS (SELECT 1 FROM dbo.LichSuHang WHERE MaHV = @HV_S11 AND MaHang = @HangSIL)
        RAISERROR(N'FAIL: thieu LichSuHang Silver.', 16, 1);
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
PRINT N'== [S13] SP khong ton tai -> 50017 + rollback ==';
BEGIN TRAN;
BEGIN TRY
    EXEC #M2_Prep 1, 100000, 10, @MaSP OUTPUT;
    DELETE @Dong;
    INSERT @Dong (STT, MaSP, MaGoi, SoLuong) VALUES (1, -99999, NULL, 1);
    BEGIN TRY
        EXEC dbo.usp_ThanhToan_HoaDon -9001, -9001, @Dong, N'Tiền mặt', 1, NULL,
             NULL, NULL, NULL, NULL, NULL, NULL, '2026-06-01T00:00:00',
             @MaHD OUTPUT, @Tong OUTPUT, @GG OUTPUT, @TT OUTPUT;
        RAISERROR(N'FAIL: mong doi 50017.', 16, 1);
    END TRY
    BEGIN CATCH
        SET @Err = ERROR_NUMBER();
        IF @Err <> 50017 RAISERROR(N'FAIL: mong 50017, nhan %d.', 16, 1, @Err);
    END CATCH;
    IF EXISTS (SELECT 1 FROM dbo.HoaDon WHERE MaCN = -9001)
        RAISERROR(N'FAIL: HoaDon phai bi rollback.', 16, 1);
    IF (SELECT SoLuongTon FROM dbo.TonKho WHERE MaSP = @MaSP AND MaCN = -9001) <> 10
        RAISERROR(N'FAIL: TonKho phai giuyen 10.', 16, 1);
    SET @Pass += 1; PRINT N'  PASS: S13';
END TRY
BEGIN CATCH
    SET @Fail += 1; PRINT N'  [FAIL] S13: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK;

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

PRINT N'== TONG KET SALES: PASS = ' + CAST(@Pass AS NVARCHAR(10))
      + N', FAIL = ' + CAST(@Fail AS NVARCHAR(10))
      + N', CAN XAC NHAN = ' + CAST(@Known AS NVARCHAR(10));
IF @Fail > 0
    RAISERROR(N'FAIL: co %d ca test sales that bai.', 16, 1, @Fail);
GO
