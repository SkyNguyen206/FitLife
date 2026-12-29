/* =====================================================================
   30_test_facility.sql - FitLife Hub / GD2
   [OWNER: TAI] KT-06 (KB-08 + KB-09 [V5], DM-08) - bang chung Chuong 4

   Cach do (dung quy uoc Bao cao GD 2):
     SET STATISTICS IO ON; SET STATISTICS TIME ON + Actual Execution Plan
     + 3 lan chay moi cau hinh (Baseline-1..3, Optim-1..3).
   - Du lieu that: dbo.LichHenPT (238.288 dong, full seed).
     Khong con bang mo phong LichHenPT_V5Bench.
   - Baseline: gom buoi theo lh.MaCN (sai RB-21), KHONG co filtered index
     phu tro tren LichHenPT -> quet bang lon.
   - Optim: gom theo HLV/ngay truoc, JOIN truc tiep dbo.LichSuCongTac tai ngay day;
     ep dung filtered index IX_LichHenPT_ThoiGianBatDau_MaHLV bang index hint
     de truy van seek/scan dung tap lich da hoan thanh.
   - Script tu dong DROP filtered index benchmark o dau de moi lan chay deu do
     duoc Baseline that; index duoc tao lai truoc 3 lan Optim.
   - Chay bang sqlcmd: -f 65001; bat buoc SET QUOTED_IDENTIFIER ON
     (do filtered index IX_LichSuCongTac_MaNV_DangMo va filtered index LichHenPT).
   - Chup 2 anh Actual Plan cho 4.3: bat Actual Plan (trong SSMS/VS Code)
     roi chay TOAN BO script mot lan, lay anh plan cua Baseline-1 va Optim-1;
     doc IO/TIME o tab Messages. KHONG tu dien so do khi chua chay thuc.
   ===================================================================== */
USE FitLifeHub;
GO
SET NOCOUNT ON;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO

/* ---------------------------------------------------------------------
   0) RB-03/14/15/16: kiem tra dieu kien dieu chuyen, rollback toan bo test.
   --------------------------------------------------------------------- */
PRINT N'== KIEM TRA RB-03/14/15/16: sp_DieuChuyenNhanVien ==';
DECLARE @NgayBatDauTest DATE,
        @NgayHienTaiTest DATE = CAST(GETDATE() AS DATE),
        @NgayTuongLaiTest DATE = DATEADD(DAY, 1, CAST(GETDATE() AS DATE));
SELECT @NgayBatDauTest = NgayBatDau
FROM dbo.LichSuCongTac
WHERE MaNV = 1 AND NgayKetThuc IS NULL;

DECLARE @DaThayDoiTest BIT,
        @MaCNHienTaiTest INT,
        @NgaySauBatDauTest DATE;

BEGIN TRANSACTION;
    UPDATE dbo.NhanVien
    SET TrangThai = N'Đã nghỉ'
    WHERE MaNV = 61;

    IF @@ROWCOUNT <> 1
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 51006, N'Test RB-09 failed: employee 61 is missing.', 1;
    END;

    BEGIN TRY
        EXEC dbo.sp_DieuChuyenNhanVien
             @MaNV = 61,
             @MaCNMoi = 2,
             @NgayApDung = '2026-06-01';
        THROW 51007, N'Test RB-09 failed: terminated employee was transferred.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_MESSAGE() NOT LIKE N'RB-09: Nhan vien khong o trang thai Dang lam.%'
        BEGIN
            IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
            THROW;
        END;
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    END CATCH;
PRINT N'PASS RB-09: nhan vien da nghi viec bi tu choi dieu chuyen.';

DECLARE @NVLichSuDong INT, @NgayBatDauLichSuDong DATE;
SELECT TOP (1) @NVLichSuDong = MaNV, @NgayBatDauLichSuDong = NgayBatDau
FROM dbo.LichSuCongTac
WHERE NgayKetThuc IS NOT NULL
ORDER BY MaNV, NgayBatDau;

IF @NVLichSuDong IS NULL
    THROW 51008, N'Test RB-17 failed: no closed work-history row exists.', 1;

BEGIN TRANSACTION;
    BEGIN TRY
        DELETE FROM dbo.LichSuCongTac
        WHERE MaNV = @NVLichSuDong
          AND NgayBatDau = @NgayBatDauLichSuDong;
        THROW 51009, N'Test RB-17 failed: work-history deletion was accepted.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_MESSAGE() NOT LIKE N'RB-17: Khong duoc xoa lich su cong tac%'
        BEGIN
            IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
            THROW;
        END;
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    END CATCH;
PRINT N'PASS RB-17: khong the xoa lich su cong tac.';

BEGIN TRANSACTION;
    EXEC dbo.sp_TinhHoaHongPT @Thang = 6, @Nam = 2026;
    IF NOT EXISTS (SELECT 1 FROM dbo.HoaHongPT WHERE Thang = 6 AND Nam = 2026)
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 51010, N'Test RB-26 failed: hoa hong was not generated.', 1;
    END;
    ROLLBACK TRANSACTION;
PRINT N'PASS RB-26: sp_TinhHoaHongPT ghi dung schema HoaHongPT.';

BEGIN TRANSACTION;
    IF NOT EXISTS (SELECT 1 FROM dbo.MucHoaHongPT WHERE NgayApDung = '2026-06-15')
        INSERT INTO dbo.MucHoaHongPT (NgayApDung, SoTien) VALUES ('2026-06-15', 125000);

    UPDATE dbo.KyHoaHong
    SET NgayApDung = '2026-10-01'
    WHERE Thang = 7 AND Nam = 2026;

    EXEC dbo.sp_TinhHoaHongPT @Thang = 7, @Nam = 2026;

    IF EXISTS (
        SELECT 1
        FROM dbo.KyHoaHong AS k
        WHERE k.Thang = 7 AND k.Nam = 2026
          AND k.NgayApDung <> '2026-06-15'
    )
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 51011, N'Test RB-25 failed: nearest applicable rate was not selected.', 1;
    END;
    ROLLBACK TRANSACTION;
PRINT N'PASS RB-25: sp_TinhHoaHongPT chon muc ap dung gan nhat khong sau dau thang.';

BEGIN TRANSACTION;
    DECLARE @MaNVTest INT;
    SELECT TOP (1) @MaNVTest = nv.MaNV
    FROM dbo.NhanVien AS nv
    JOIN dbo.LichSuCongTac AS ls ON ls.MaNV = nv.MaNV AND ls.NgayKetThuc IS NULL
    WHERE nv.TrangThai = N'Đang làm'
      AND ls.NgayBatDau < '2026-06-01'
      AND ls.MaCN <> 2
      AND NOT EXISTS (SELECT 1 FROM dbo.QuanLyChiNhanh AS q WHERE q.MaNV = nv.MaNV)
      AND NOT EXISTS (
          SELECT 1 FROM dbo.LichHenPT AS lh
          WHERE lh.MaHLV = nv.MaNV AND lh.MaCN = ls.MaCN
            AND lh.TrangThai = N'Đã đặt' AND lh.ThoiGianBatDau >= '2026-06-01'
      )
    ORDER BY CASE WHEN nv.MaNV = 61 THEN 0 ELSE 1 END, nv.MaNV;

    EXEC dbo.sp_DieuChuyenNhanVien
         @MaNV = @MaNVTest,
         @MaCNMoi = 2,
         @NgayApDung = '2026-06-01',
         @DaThayDoi = @DaThayDoiTest OUTPUT;
    IF @DaThayDoiTest <> 1
    BEGIN
        ROLLBACK TRANSACTION;
        THROW 51005, N'Test DM-10 failed: valid transfer did not report a change.', 1;
    END;
    ROLLBACK TRANSACTION;
PRINT N'PASS DM-10: valid transfer reports a change.';

SELECT @MaCNHienTaiTest = MaCN,
       @NgaySauBatDauTest = DATEADD(DAY, 1, NgayBatDau)
FROM dbo.LichSuCongTac
WHERE MaNV = 2 AND NgayKetThuc IS NULL;

EXEC dbo.sp_DieuChuyenNhanVien
     @MaNV = 2,
     @MaCNMoi = @MaCNHienTaiTest,
     @NgayApDung = @NgaySauBatDauTest,
     @DaThayDoi = @DaThayDoiTest OUTPUT;
IF @DaThayDoiTest <> 0
    THROW 51004, N'Test DM-10 failed: same-branch transfer reported a change.', 1;
PRINT N'PASS DM-10: same-branch transfer reports no change.';

BEGIN TRANSACTION;
    UPDATE dbo.ChiNhanh
    SET TrangThai = N'Ngừng hoạt động'
    WHERE MaCN = 12;

    BEGIN TRY
        EXEC dbo.sp_DieuChuyenNhanVien
             @MaNV = 1, @MaCNMoi = 12, @NgayApDung = @NgayHienTaiTest;
        THROW 51000, N'Test RB-03/14 failed: inactive branch was accepted.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_MESSAGE() NOT LIKE N'RB-03/14:%'
        BEGIN
            IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
            THROW;
        END;
        PRINT N'PASS RB-03/14: chi nhanh dung hoat dong bi tu choi.';
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    END CATCH;

BEGIN TRANSACTION;
    BEGIN TRY
        EXEC dbo.sp_DieuChuyenNhanVien
             @MaNV = 1, @MaCNMoi = 12, @NgayApDung = @NgayBatDauTest;
        THROW 51001, N'Test RB-15 failed: non-later effective date was accepted.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_MESSAGE() NOT LIKE N'RB-15: Ngày hiệu lực phải sau%'
        BEGIN
            IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
            THROW;
        END;
        PRINT N'PASS RB-15: ngay hieu luc khong sau ngay bat dau hien tai bi tu choi.';
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    END CATCH;

BEGIN TRANSACTION;
    BEGIN TRY
        EXEC dbo.sp_DieuChuyenNhanVien
             @MaNV = 1,
             @MaCNMoi = 12,
             @NgayApDung = @NgayTuongLaiTest;
        THROW 51002, N'Test RB-15 failed: future effective date was accepted.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_MESSAGE() NOT LIKE N'RB-15: Ngày hiệu lực không được ở tương lai%'
        BEGIN
            IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
            THROW;
        END;
        PRINT N'PASS RB-15: ngay hieu luc trong tuong lai bi tu choi.';
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    END CATCH;

BEGIN TRANSACTION;
    UPDATE dbo.KyHoaHong
    SET TrangThai = N'Đã chốt'
    WHERE Thang = 6 AND Nam = 2026;

    BEGIN TRY
        EXEC dbo.sp_DieuChuyenNhanVien
             @MaNV = 1, @MaCNMoi = 1, @NgayApDung = '2026-06-20';
        THROW 51003, N'Test RB-16 failed: transfer in a closed period was accepted.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_MESSAGE() NOT LIKE N'RB-16:%'
        BEGIN
            IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
            THROW;
        END;
        PRINT N'PASS RB-16: dieu chuyen trong ky da chot bi tu choi.';
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    END CATCH;
GO

/* ---------------------------------------------------------------------
   1) [4.1] So dong that te + kiem tra FK mo coi (phai = 0)
   --------------------------------------------------------------------- */
PRINT N'== [4.1] SO DONG THUC TE ==';
SELECT N'ChiNhanh'        AS Bang, COUNT(*) AS SoDong FROM dbo.ChiNhanh
UNION ALL SELECT N'NhanVien',             COUNT(*) FROM dbo.NhanVien
UNION ALL SELECT N'HLV',                  COUNT(*) FROM dbo.HLV
UNION ALL SELECT N'LichSuCongTac',        COUNT(*) FROM dbo.LichSuCongTac
UNION ALL SELECT N'MucHoaHongPT',         COUNT(*) FROM dbo.MucHoaHongPT
UNION ALL SELECT N'KyHoaHong',            COUNT(*) FROM dbo.KyHoaHong
UNION ALL SELECT N'HoaHongPT',            COUNT(*) FROM dbo.HoaHongPT
UNION ALL SELECT N'LichHenPT',            COUNT(*) FROM dbo.LichHenPT
UNION ALL SELECT N'DanhGiaHLV',           COUNT(*) FROM dbo.DanhGiaHLV;
GO

PRINT N'== [4.1] KIEM TRA FK MO COI (tat ca phai = 0) ==';
SELECT N'FK_HLV_MaNV -> NhanVien' AS KhoaNgoai, COUNT(*) AS SoDongMoCoi
FROM dbo.HLV h LEFT JOIN dbo.NhanVien nv ON nv.MaNV = h.MaNV WHERE nv.MaNV IS NULL
UNION ALL
SELECT N'FK_LichSuCongTac_MaNV -> NhanVien', COUNT(*)
FROM dbo.LichSuCongTac l LEFT JOIN dbo.NhanVien nv ON nv.MaNV = l.MaNV WHERE nv.MaNV IS NULL
UNION ALL
SELECT N'FK_LichSuCongTac_MaCN -> ChiNhanh', COUNT(*)
FROM dbo.LichSuCongTac l LEFT JOIN dbo.ChiNhanh c ON c.MaCN = l.MaCN WHERE c.MaCN IS NULL
UNION ALL
SELECT N'FK_HoaHongPT_MaNV -> HLV', COUNT(*)
FROM dbo.HoaHongPT hh LEFT JOIN dbo.HLV h ON h.MaNV = hh.MaNV WHERE h.MaNV IS NULL
UNION ALL
SELECT N'FK_HoaHongPT_MaCN -> ChiNhanh', COUNT(*)
FROM dbo.HoaHongPT hh LEFT JOIN dbo.ChiNhanh c ON c.MaCN = hh.MaCN WHERE c.MaCN IS NULL
UNION ALL
SELECT N'FK_HoaHongPT_Ky -> KyHoaHong', COUNT(*)
FROM dbo.HoaHongPT hh LEFT JOIN dbo.KyHoaHong k ON k.Thang = hh.Thang AND k.Nam = hh.Nam WHERE k.Thang IS NULL
UNION ALL
SELECT N'FK_KyHoaHong_NgayApDung -> MucHoaHongPT', COUNT(*)
FROM dbo.KyHoaHong k LEFT JOIN dbo.MucHoaHongPT m ON m.NgayApDung = k.NgayApDung WHERE m.NgayApDung IS NULL
UNION ALL
SELECT N'FK_LichHenPT_MaHV -> HoiVien', COUNT(*)
FROM dbo.LichHenPT lh LEFT JOIN dbo.HoiVien hv ON hv.MaHV = lh.MaHV WHERE hv.MaHV IS NULL
UNION ALL
SELECT N'FK_LichHenPT_MaGoiDM_MaHV -> GoiDaMua', COUNT(*)
FROM dbo.LichHenPT lh LEFT JOIN dbo.GoiDaMua g ON g.MaGoiDM = lh.MaGoiDM AND g.MaHV = lh.MaHV WHERE g.MaGoiDM IS NULL
UNION ALL
SELECT N'FK_LichHenPT_MaHLV -> HLV', COUNT(*)
FROM dbo.LichHenPT lh LEFT JOIN dbo.HLV h ON h.MaNV = lh.MaHLV WHERE h.MaNV IS NULL
UNION ALL
SELECT N'FK_LichHenPT_MaCN -> ChiNhanh', COUNT(*)
FROM dbo.LichHenPT lh LEFT JOIN dbo.ChiNhanh c ON c.MaCN = lh.MaCN WHERE c.MaCN IS NULL
UNION ALL
SELECT N'FK_DanhGiaHLV_MaLichHen -> LichHenPT', COUNT(*)
FROM dbo.DanhGiaHLV dg LEFT JOIN dbo.LichHenPT lh ON lh.MaLichHen = dg.MaLichHen WHERE lh.MaLichHen IS NULL;
GO

/* ---------------------------------------------------------------------
   2) Dam bao Baseline khong co filtered index phu tro
   --------------------------------------------------------------------- */
IF EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE name = N'IX_LichHenPT_ThoiGianBatDau_MaHLV'
      AND object_id = OBJECT_ID(N'dbo.LichHenPT')
)
    DROP INDEX IX_LichHenPT_ThoiGianBatDau_MaHLV ON dbo.LichHenPT;
GO

PRINT N'== BAT DAU DO KT-06: ky thang 6/2026 (@Tu = 2026-06-01, @Den = 2026-07-01) ==';
SET STATISTICS IO ON;
SET STATISTICS TIME ON;
GO

/* ---------------------------------------------------------------------
   3) BASELINE x3: lay MaCN tu lich hen (sai RB-21), quet bang lon
   --------------------------------------------------------------------- */
DECLARE @Tu DATE = '2026-06-01', @Den DATE = '2026-07-01';
PRINT N'=== KT-06 Baseline-1 ===';
SELECT lh.MaHLV, lh.MaCN, COUNT(*) AS SoBuoi
FROM dbo.LichHenPT AS lh
WHERE lh.TrangThai = N'Đã hoàn thành'
  AND lh.ThoiGianBatDau >= @Tu
  AND lh.ThoiGianBatDau <  @Den
GROUP BY lh.MaHLV, lh.MaCN
ORDER BY lh.MaHLV, lh.MaCN
OPTION (RECOMPILE);
GO

DECLARE @Tu DATE = '2026-06-01', @Den DATE = '2026-07-01';
PRINT N'=== KT-06 Baseline-2 ===';
SELECT lh.MaHLV, lh.MaCN, COUNT(*) AS SoBuoi
FROM dbo.LichHenPT AS lh
WHERE lh.TrangThai = N'Đã hoàn thành'
  AND lh.ThoiGianBatDau >= @Tu
  AND lh.ThoiGianBatDau <  @Den
GROUP BY lh.MaHLV, lh.MaCN
ORDER BY lh.MaHLV, lh.MaCN
OPTION (RECOMPILE);
GO

DECLARE @Tu DATE = '2026-06-01', @Den DATE = '2026-07-01';
PRINT N'=== KT-06 Baseline-3 ===';
SELECT lh.MaHLV, lh.MaCN, COUNT(*) AS SoBuoi
FROM dbo.LichHenPT AS lh
WHERE lh.TrangThai = N'Đã hoàn thành'
  AND lh.ThoiGianBatDau >= @Tu
  AND lh.ThoiGianBatDau <  @Den
GROUP BY lh.MaHLV, lh.MaCN
ORDER BY lh.MaHLV, lh.MaCN
OPTION (RECOMPILE);
GO

/* ---------------------------------------------------------------------
   4) Tao filtered index cho cau hinh Sau
      (trung ten voi index toi uu trong 01_schema/02_indexes.sql)
   --------------------------------------------------------------------- */
IF NOT EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE name = N'IX_LichHenPT_ThoiGianBatDau_MaHLV'
      AND object_id = OBJECT_ID(N'dbo.LichHenPT')
)
CREATE NONCLUSTERED INDEX IX_LichHenPT_ThoiGianBatDau_MaHLV
    ON dbo.LichHenPT (ThoiGianBatDau, MaHLV)
    WHERE TrangThai = N'Đã hoàn thành';
GO

/* ---------------------------------------------------------------------
   5) OPTIM x3: gom theo HLV/ngay truoc, JOIN truc tiep LichSuCongTac tai ngay day (RB-21)
   --------------------------------------------------------------------- */
DECLARE @Tu DATE = '2026-06-01', @Den DATE = '2026-07-01';
PRINT N'=== KT-06 Optim-1 ===';
;WITH TheoNgay AS (
    SELECT lh.MaHLV,
           CAST(lh.ThoiGianBatDau AS DATE) AS NgayDay,
           COUNT(*) AS SoBuoiNgay
    FROM dbo.LichHenPT AS lh WITH (INDEX(IX_LichHenPT_ThoiGianBatDau_MaHLV))
    WHERE lh.TrangThai = N'Đã hoàn thành'
      AND lh.ThoiGianBatDau >= @Tu
      AND lh.ThoiGianBatDau <  @Den
    GROUP BY lh.MaHLV, CAST(lh.ThoiGianBatDau AS DATE)
)
SELECT t.MaHLV,
       c.MaCN,
       SUM(t.SoBuoiNgay) AS SoBuoi
FROM TheoNgay AS t
JOIN dbo.LichSuCongTac AS c
  ON c.MaNV = t.MaHLV
 AND c.NgayBatDau <= t.NgayDay
 AND (c.NgayKetThuc IS NULL OR c.NgayKetThuc >= t.NgayDay)
GROUP BY t.MaHLV, c.MaCN
ORDER BY t.MaHLV, c.MaCN
OPTION (RECOMPILE);
GO

DECLARE @Tu DATE = '2026-06-01', @Den DATE = '2026-07-01';
PRINT N'=== KT-06 Optim-2 ===';
;WITH TheoNgay AS (
    SELECT lh.MaHLV,
           CAST(lh.ThoiGianBatDau AS DATE) AS NgayDay,
           COUNT(*) AS SoBuoiNgay
    FROM dbo.LichHenPT AS lh WITH (INDEX(IX_LichHenPT_ThoiGianBatDau_MaHLV))
    WHERE lh.TrangThai = N'Đã hoàn thành'
      AND lh.ThoiGianBatDau >= @Tu
      AND lh.ThoiGianBatDau <  @Den
    GROUP BY lh.MaHLV, CAST(lh.ThoiGianBatDau AS DATE)
)
SELECT t.MaHLV,
       c.MaCN,
       SUM(t.SoBuoiNgay) AS SoBuoi
FROM TheoNgay AS t
JOIN dbo.LichSuCongTac AS c
  ON c.MaNV = t.MaHLV
 AND c.NgayBatDau <= t.NgayDay
 AND (c.NgayKetThuc IS NULL OR c.NgayKetThuc >= t.NgayDay)
GROUP BY t.MaHLV, c.MaCN
ORDER BY t.MaHLV, c.MaCN
OPTION (RECOMPILE);
GO

DECLARE @Tu DATE = '2026-06-01', @Den DATE = '2026-07-01';
PRINT N'=== KT-06 Optim-3 ===';
;WITH TheoNgay AS (
    SELECT lh.MaHLV,
           CAST(lh.ThoiGianBatDau AS DATE) AS NgayDay,
           COUNT(*) AS SoBuoiNgay
    FROM dbo.LichHenPT AS lh WITH (INDEX(IX_LichHenPT_ThoiGianBatDau_MaHLV))
    WHERE lh.TrangThai = N'Đã hoàn thành'
      AND lh.ThoiGianBatDau >= @Tu
      AND lh.ThoiGianBatDau <  @Den
    GROUP BY lh.MaHLV, CAST(lh.ThoiGianBatDau AS DATE)
)
SELECT t.MaHLV,
       c.MaCN,
       SUM(t.SoBuoiNgay) AS SoBuoi
FROM TheoNgay AS t
JOIN dbo.LichSuCongTac AS c
  ON c.MaNV = t.MaHLV
 AND c.NgayBatDau <= t.NgayDay
 AND (c.NgayKetThuc IS NULL OR c.NgayKetThuc >= t.NgayDay)
GROUP BY t.MaHLV, c.MaCN
ORDER BY t.MaHLV, c.MaCN
OPTION (RECOMPILE);
GO

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;
GO

/* ---------------------------------------------------------------------
   6) Kiem chung dung sai: lech CN Baseline vs Sau (RB-21)
   --------------------------------------------------------------------- */
PRINT N'== [KT-06] CAC NHOM LECH CHI NHANH GIUA BASELINE VA SAU (RB-21) ==';
;WITH base AS (
    SELECT lh.MaHLV, lh.MaCN, COUNT(*) AS SoBuoi
    FROM dbo.LichHenPT AS lh
    WHERE lh.TrangThai = N'Đã hoàn thành'
      AND lh.ThoiGianBatDau >= '2026-06-01'
      AND lh.ThoiGianBatDau <  '2026-07-01'
    GROUP BY lh.MaHLV, lh.MaCN
), theo_ngay AS (
    SELECT lh.MaHLV,
           CAST(lh.ThoiGianBatDau AS DATE) AS NgayDay,
           COUNT(*) AS SoBuoiNgay
    FROM dbo.LichHenPT AS lh
    WHERE lh.TrangThai = N'Đã hoàn thành'
      AND lh.ThoiGianBatDau >= '2026-06-01'
      AND lh.ThoiGianBatDau <  '2026-07-01'
    GROUP BY lh.MaHLV, CAST(lh.ThoiGianBatDau AS DATE)
), sau AS (
    SELECT t.MaHLV,
           c.MaCN,
           SUM(t.SoBuoiNgay) AS SoBuoi
    FROM theo_ngay AS t
    JOIN dbo.LichSuCongTac AS c
      ON c.MaNV = t.MaHLV
     AND c.NgayBatDau <= t.NgayDay
     AND (c.NgayKetThuc IS NULL OR c.NgayKetThuc >= t.NgayDay)
    GROUP BY t.MaHLV, c.MaCN
)
SELECT b.MaHLV,
       b.MaCN AS MaCN_Baseline, b.SoBuoi AS SoBuoi_Baseline,
       s.MaCN AS MaCN_Dung,     s.SoBuoi AS SoBuoi_Dung
FROM base AS b
FULL OUTER JOIN sau AS s
  ON s.MaHLV = b.MaHLV
 AND s.MaCN = b.MaCN
WHERE b.SoBuoi IS NULL
   OR s.SoBuoi IS NULL
   OR b.SoBuoi <> s.SoBuoi
ORDER BY COALESCE(b.MaHLV, s.MaHLV);
GO

/* ---------------------------------------------------------------------
   6b) RB-21 fixture: tam sua MaCN cua mot lich da hoan thanh.
        Baseline phai lech; ket qua theo LichSuCongTac phai khong doi.
   --------------------------------------------------------------------- */
PRINT N'== [RB-21] FIXTURE: tam sua MaCN lich da hoan thanh (rollback) ==';
DECLARE @KT06_MaLichHen BIGINT,
        @KT06_MaCNGoc INT,
        @KT06_MaCNDung INT,
        @KT06_MaCNMoi INT,
        @KT06_SoDongLech INT;

DECLARE @KT06_OptimBefore TABLE
(
    MaHLV INT NOT NULL,
    MaCN INT NOT NULL,
    SoBuoi INT NOT NULL,
    PRIMARY KEY (MaHLV, MaCN)
);
DECLARE @KT06_BaselineAfter TABLE
(
    MaHLV INT NOT NULL,
    MaCN INT NOT NULL,
    SoBuoi INT NOT NULL,
    PRIMARY KEY (MaHLV, MaCN)
);
DECLARE @KT06_OptimAfter TABLE
(
    MaHLV INT NOT NULL,
    MaCN INT NOT NULL,
    SoBuoi INT NOT NULL,
    PRIMARY KEY (MaHLV, MaCN)
);

BEGIN TRY
    BEGIN TRANSACTION;

    SELECT TOP (1)
           @KT06_MaLichHen = lh.MaLichHen,
           @KT06_MaCNGoc = lh.MaCN,
           @KT06_MaCNDung = ls.MaCN
    FROM dbo.LichHenPT AS lh
    JOIN dbo.LichSuCongTac AS ls
      ON ls.MaNV = lh.MaHLV
     AND ls.NgayBatDau <= CAST(lh.ThoiGianBatDau AS DATE)
     AND (ls.NgayKetThuc IS NULL OR ls.NgayKetThuc >= CAST(lh.ThoiGianBatDau AS DATE))
    WHERE lh.TrangThai = N'Đã hoàn thành'
      AND lh.ThoiGianBatDau >= '2026-06-01'
      AND lh.ThoiGianBatDau <  '2026-07-01'
    ORDER BY lh.MaLichHen;

    IF @KT06_MaLichHen IS NULL
        THROW 51011, N'RB-21 fixture failed: no completed June appointment with work history exists.', 1;

    SELECT TOP (1) @KT06_MaCNMoi = MaCN
    FROM dbo.ChiNhanh
    WHERE MaCN <> @KT06_MaCNGoc
      AND MaCN <> @KT06_MaCNDung
    ORDER BY MaCN;

    IF @KT06_MaCNMoi IS NULL
        THROW 51012, N'RB-21 fixture failed: no alternate valid branch exists.', 1;

    ;WITH TheoNgay AS
    (
        SELECT lh.MaHLV,
               CAST(lh.ThoiGianBatDau AS DATE) AS NgayDay,
               COUNT(*) AS SoBuoiNgay
        FROM dbo.LichHenPT AS lh
        WHERE lh.TrangThai = N'Đã hoàn thành'
          AND lh.ThoiGianBatDau >= '2026-06-01'
          AND lh.ThoiGianBatDau <  '2026-07-01'
        GROUP BY lh.MaHLV, CAST(lh.ThoiGianBatDau AS DATE)
    )
    INSERT INTO @KT06_OptimBefore (MaHLV, MaCN, SoBuoi)
    SELECT t.MaHLV, c.MaCN, SUM(t.SoBuoiNgay)
    FROM TheoNgay AS t
    JOIN dbo.LichSuCongTac AS c
      ON c.MaNV = t.MaHLV
     AND c.NgayBatDau <= t.NgayDay
     AND (c.NgayKetThuc IS NULL OR c.NgayKetThuc >= t.NgayDay)
    GROUP BY t.MaHLV, c.MaCN;

    UPDATE dbo.LichHenPT
    SET MaCN = @KT06_MaCNMoi
    WHERE MaLichHen = @KT06_MaLichHen
      AND TrangThai = N'Đã hoàn thành';

    IF @@ROWCOUNT <> 1
        THROW 51013, N'RB-21 fixture failed: appointment branch was not updated.', 1;

    INSERT INTO @KT06_BaselineAfter (MaHLV, MaCN, SoBuoi)
    SELECT lh.MaHLV, lh.MaCN, COUNT(*)
    FROM dbo.LichHenPT AS lh
    WHERE lh.TrangThai = N'Đã hoàn thành'
      AND lh.ThoiGianBatDau >= '2026-06-01'
      AND lh.ThoiGianBatDau <  '2026-07-01'
    GROUP BY lh.MaHLV, lh.MaCN;

    ;WITH TheoNgay AS
    (
        SELECT lh.MaHLV,
               CAST(lh.ThoiGianBatDau AS DATE) AS NgayDay,
               COUNT(*) AS SoBuoiNgay
        FROM dbo.LichHenPT AS lh
        WHERE lh.TrangThai = N'Đã hoàn thành'
          AND lh.ThoiGianBatDau >= '2026-06-01'
          AND lh.ThoiGianBatDau <  '2026-07-01'
        GROUP BY lh.MaHLV, CAST(lh.ThoiGianBatDau AS DATE)
    )
    INSERT INTO @KT06_OptimAfter (MaHLV, MaCN, SoBuoi)
    SELECT t.MaHLV, c.MaCN, SUM(t.SoBuoiNgay)
    FROM TheoNgay AS t
    JOIN dbo.LichSuCongTac AS c
      ON c.MaNV = t.MaHLV
     AND c.NgayBatDau <= t.NgayDay
     AND (c.NgayKetThuc IS NULL OR c.NgayKetThuc >= t.NgayDay)
    GROUP BY t.MaHLV, c.MaCN;

    SELECT @KT06_SoDongLech = COUNT(*)
    FROM @KT06_BaselineAfter AS b
    FULL OUTER JOIN @KT06_OptimAfter AS o
      ON o.MaHLV = b.MaHLV
     AND o.MaCN = b.MaCN
    WHERE b.MaHLV IS NULL
       OR o.MaHLV IS NULL
       OR b.SoBuoi <> o.SoBuoi;

    IF @KT06_SoDongLech = 0
        THROW 51014, N'RB-21 fixture failed: changed baseline did not diverge from correct grouping.', 1;

    IF EXISTS (
        SELECT MaHLV, MaCN, SoBuoi FROM @KT06_OptimBefore
        EXCEPT
        SELECT MaHLV, MaCN, SoBuoi FROM @KT06_OptimAfter
    )
    OR EXISTS (
        SELECT MaHLV, MaCN, SoBuoi FROM @KT06_OptimAfter
        EXCEPT
        SELECT MaHLV, MaCN, SoBuoi FROM @KT06_OptimBefore
    )
        THROW 51015, N'RB-21 fixture failed: optimized grouping changed after MaCN-only update.', 1;

    ROLLBACK TRANSACTION;
    PRINT N'PASS RB-21 fixture: baseline diverged; optimized grouping unchanged; update rolled back.';
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;
    PRINT N'FAIL RB-21 fixture: ' + ERROR_MESSAGE();
    THROW;
END CATCH;
GO

/* ---------------------------------------------------------------------
   7) Doi chieu ket qua Sau voi HoaHongPT (RB-26/28) + mau TongHoaHong
   --------------------------------------------------------------------- */
PRINT N'== [RB-26/28] SO DONG HoaHongPT LECH VOI KET QUA SAU (phai = 0) ==';
;WITH theo_ngay AS (
    SELECT lh.MaHLV,
           CAST(lh.ThoiGianBatDau AS DATE) AS NgayDay,
           COUNT(*) AS SoBuoiNgay
    FROM dbo.LichHenPT AS lh
    WHERE lh.TrangThai = N'Đã hoàn thành'
      AND lh.ThoiGianBatDau >= '2026-06-01'
      AND lh.ThoiGianBatDau <  '2026-07-01'
    GROUP BY lh.MaHLV, CAST(lh.ThoiGianBatDau AS DATE)
), sau AS (
    SELECT t.MaHLV,
           c.MaCN,
           SUM(t.SoBuoiNgay) AS SoBuoi
    FROM theo_ngay AS t
    JOIN dbo.LichSuCongTac AS c
      ON c.MaNV = t.MaHLV
     AND c.NgayBatDau <= t.NgayDay
     AND (c.NgayKetThuc IS NULL OR c.NgayKetThuc >= t.NgayDay)
    GROUP BY t.MaHLV, c.MaCN
), hh6 AS (
    SELECT MaNV, MaCN, SoBuoi
    FROM dbo.HoaHongPT
    WHERE Thang = 6 AND Nam = 2026
)
SELECT COUNT(*) AS SoDongLech
FROM sau AS s
FULL OUTER JOIN hh6 AS hh
  ON hh.MaNV = s.MaHLV
 AND hh.MaCN = s.MaCN
WHERE hh.SoBuoi IS NULL
   OR s.SoBuoi IS NULL
   OR hh.SoBuoi <> s.SoBuoi;
GO

PRINT N'== [RB-26] MAU TongHoaHong = SoBuoi * MucHoaHongPT.SoTien (tinh khi truy van) ==';
SELECT TOP (5) hh.MaNV, hh.MaCN, hh.Thang, hh.Nam, hh.SoBuoi,
       ky.NgayApDung, m.SoTien AS MucHoaHongApDung,
       hh.SoBuoi * m.SoTien AS TongHoaHong
FROM dbo.HoaHongPT AS hh
JOIN dbo.KyHoaHong AS ky ON ky.Thang = hh.Thang AND ky.Nam = hh.Nam
JOIN dbo.MucHoaHongPT AS m ON m.NgayApDung = ky.NgayApDung
WHERE hh.Thang = 6 AND hh.Nam = 2026
ORDER BY hh.SoBuoi DESC, hh.MaNV;
GO

PRINT N'== HUONG DAN: bat Actual Plan (MSSQL), chay toan bo script 1 lan de luu log Messages + 2 anh plan (Baseline-1, Optim-1) cho muc 4.3 ==';
GO
