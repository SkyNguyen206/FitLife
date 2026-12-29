/* =====================================================================
   30_procs_facility.sql - FitLife Hub / GD2
   [OWNER: TAI] Module 1 [V5]: KB-08, KB-09 (8 doi tuong da chot o Chuong 3)
     - fn_XacDinhChiNhanhTaiNgay   (RB-08, RB-18, RB-21)
     - sp_DieuChuyenNhanVien       (RB-03,09,10,11,14,15,16,18)
     - sp_TinhHoaHongPT            (RB-19..RB-30)
     - sp_ChotKyHoaHong            (RB-16, RB-29)
     - TRG_LichSuCongTac_KhoangCongTac (RB-08,12,13,17)
     - TRG_MucHoaHongPT_AppendOnly     (RB-24, RB-27)
     - TRG_KyHoaHong_KhoaKyChot        (RB-16, RB-29)
     - TRG_KyHoaHong_ChanMoKhoa        (RB-29)

   LU Y: sp_TinhHoaHongPT doc bang that dbo.LichHenPT (Chuong 2.3, cung bo
         du lieu seed 05_seed_roles_hr_pt.sql). HoaHongPT luu MaNV va SoBuoi;
         muc hoa hong duoc tham chieu qua KyHoaHong.NgayApDung (RB-25/26).
   ===================================================================== */
USE FitLifeHub;
GO
SET ANSI_NULLS ON;
GO
SET QUOTED_IDENTIFIER ON;
GO
SET NOCOUNT ON;
GO

/* ---------------------------------------------------------------------
   1) fn_XacDinhChiNhanhTaiNgay (KB-08, KB-09)
      Tra ve MaCN cua ban LichSuCongTac chua ngay @NgayD
      (khoang [NgayBatDau, NgayKetThuc], NgayKetThuc = NULL la dang mo).
   --------------------------------------------------------------------- */
CREATE OR ALTER FUNCTION dbo.fn_XacDinhChiNhanhTaiNgay
(
    @MaNV  INT,
    @NgayD DATE
)
RETURNS INT
AS
BEGIN
    DECLARE @MaCN INT = NULL;

    SELECT @MaCN = l.MaCN
    FROM dbo.LichSuCongTac AS l
    WHERE l.MaNV = @MaNV
      AND l.NgayBatDau <= @NgayD
      AND (l.NgayKetThuc IS NULL OR l.NgayKetThuc >= @NgayD);

    RETURN @MaCN;
END;
GO

DROP FUNCTION IF EXISTS dbo.fn_XacDinhChiNhanhTaiNgay_ITVF;
GO

/* ---------------------------------------------------------------------
   2) TRG_LichSuCongTac_KhoangCongTac (KB-08)
      Chan chong lap, khe ho va 2 ban dang mo cua cung nhan vien.
      Quy uoc: khoang inclusive hai dau; ban moi bat dau = NgayKetThuc + 1.
   --------------------------------------------------------------------- */
CREATE OR ALTER TRIGGER dbo.TRG_LichSuCongTac_KhoangCongTac
ON dbo.LichSuCongTac
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (SELECT 1 FROM deleted)
       AND NOT EXISTS (SELECT 1 FROM inserted)
    BEGIN
        RAISERROR(N'RB-17: Khong duoc xoa lich su cong tac.', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END;

    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;

    /* 2a) Khong duoc chong lap khoang cua cung MaNV */
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN dbo.LichSuCongTac AS o
          ON o.MaNV = i.MaNV
         AND o.NgayBatDau <> i.NgayBatDau
         AND o.NgayBatDau <= ISNULL(i.NgayKetThuc, CONVERT(DATE, '9999-12-31'))
         AND ISNULL(o.NgayKetThuc, CONVERT(DATE, '9999-12-31')) >= i.NgayBatDau
    )
    BEGIN
        RAISERROR(N'RB-12/17: LichSuCongTac bi chong lap khoang cong tac.', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END;

    /* 2b) Khong duoc co khe ho voi ban ngay truoc (hoac ban truoc chua dong) */
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        CROSS APPLY (
            SELECT TOP (1) p.NgayKetThuc
            FROM dbo.LichSuCongTac AS p
            WHERE p.MaNV = i.MaNV
              AND p.NgayBatDau < i.NgayBatDau
            ORDER BY p.NgayBatDau DESC
        ) AS prev
        WHERE prev.NgayKetThuc IS NULL
           OR DATEADD(DAY, 1, prev.NgayKetThuc) <> i.NgayBatDau
    )
    BEGIN
        RAISERROR(N'RB-12/13: LichSuCongTac co khe ho hoac ban truoc chua dong.', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END;

    /* 2c) Khong duoc co khe ho voi ban ngay sau (hoac dong ban hien tai qua muon) */
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        CROSS APPLY (
            SELECT TOP (1) n.NgayBatDau
            FROM dbo.LichSuCongTac AS n
            WHERE n.MaNV = i.MaNV
              AND n.NgayBatDau > i.NgayBatDau
            ORDER BY n.NgayBatDau ASC
        ) AS nxt
        WHERE i.NgayKetThuc IS NULL
           OR DATEADD(DAY, 1, i.NgayKetThuc) <> nxt.NgayBatDau
    )
    BEGIN
        RAISERROR(N'RB-12/13: LichSuCongTac co khe ho truoc ban ke tiep.', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END;

    /* 2d) RB-08: moi MaNV chi co 1 ban dang mo (bo tro cho unique filtered index) */
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        WHERE i.NgayKetThuc IS NULL
          AND (
              SELECT COUNT(*)
              FROM dbo.LichSuCongTac AS x
              WHERE x.MaNV = i.MaNV
                AND x.NgayKetThuc IS NULL
          ) > 1
    )
    BEGIN
        RAISERROR(N'RB-08: Nhan vien khong the co hon 1 ban cong tac dang mo.', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END;

    /* 2e) RB-03/09: ban cong tac dang mo phai thuoc CN dang hoat dong */
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN dbo.ChiNhanh AS cn ON cn.MaCN = i.MaCN
        WHERE i.NgayKetThuc IS NULL
          AND cn.TrangThai <> N'Đang hoạt động'
    )
    BEGIN
        RAISERROR(N'RB-03/09: Chi nhanh cua ban cong tac dang mo da ngung hoat dong.', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END;

    /* 2f) RB-17: khong duoc sua ban ghi cong tac da ket thuc */
    IF EXISTS (
        SELECT 1
        FROM deleted AS d
        WHERE d.NgayKetThuc IS NOT NULL
    )
    BEGIN
        RAISERROR(N'RB-17: Khong duoc sua ban ghi cong tac da ket thuc.', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END;
END;
GO

/* ---------------------------------------------------------------------
   3) sp_DieuChuyenNhanVien (KB-08)
      Dong ban dang mo tai ngay truoc @NgayApDung, mo ban moi tai @NgayApDung.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.sp_DieuChuyenNhanVien
    @MaNV       INT,
    @MaCNMoi    INT,
    @NgayApDung DATE,
    @DaThayDoi  BIT = 0 OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @DaThayDoi = 0;

    IF @MaNV IS NULL OR @MaCNMoi IS NULL OR @NgayApDung IS NULL
    BEGIN
        RAISERROR(N'RB-09/18: Thieu tham so dau vao.', 16, 1);
        RETURN;
    END;
    IF NOT EXISTS (SELECT 1 FROM dbo.NhanVien WHERE MaNV = @MaNV)
    BEGIN
        RAISERROR(N'RB-09: MaNV khong ton tai.', 16, 1);
        RETURN;
    END;
    IF NOT EXISTS (SELECT 1 FROM dbo.ChiNhanh WHERE MaCN = @MaCNMoi)
    BEGIN
        RAISERROR(N'RB-09: MaCNMoi khong ton tai.', 16, 1);
        RETURN;
    END;
    IF NOT EXISTS (
        SELECT 1
        FROM dbo.ChiNhanh
        WHERE MaCN = @MaCNMoi
          AND TrangThai = N'Đang hoạt động'
    )
    BEGIN
        RAISERROR(N'RB-03/14: Chi nhánh đích đã ngừng hoạt động.', 16, 1);
        RETURN;
    END;

    BEGIN TRANSACTION;
        IF NOT EXISTS (
            SELECT 1
            FROM dbo.NhanVien WITH (UPDLOCK, HOLDLOCK)
            WHERE MaNV = @MaNV
              AND TrangThai = N'Đang làm'
        )
        BEGIN
            ROLLBACK TRANSACTION;
            RAISERROR(N'RB-09: Nhan vien khong o trang thai Dang lam.', 16, 1);
            RETURN;
        END;

        DECLARE @MaCNHienTai INT, @NgayBatDauHienTai DATE;
        SELECT @MaCNHienTai = l.MaCN,
               @NgayBatDauHienTai = l.NgayBatDau
        FROM dbo.LichSuCongTac AS l WITH (UPDLOCK, HOLDLOCK)
        WHERE l.MaNV = @MaNV
          AND l.NgayKetThuc IS NULL;

        IF @MaCNHienTai IS NULL
        BEGIN
            ROLLBACK TRANSACTION;
            RAISERROR(N'RB-08/18: Khong tim thay ban cong tac dang mo cua nhan vien.', 16, 1);
            RETURN;
        END;
        IF @NgayApDung <= @NgayBatDauHienTai
        BEGIN
            ROLLBACK TRANSACTION;
            RAISERROR(N'RB-15: Ngày hiệu lực phải sau ngày bắt đầu công tác hiện tại.', 16, 1);
            RETURN;
        END;
        IF @NgayApDung > CAST(GETDATE() AS DATE)
        BEGIN
            ROLLBACK TRANSACTION;
            RAISERROR(N'RB-15: Ngày hiệu lực không được ở tương lai.', 16, 1);
            RETURN;
        END;
        IF EXISTS (
            SELECT 1
            FROM dbo.KyHoaHong
            WHERE Thang = MONTH(@NgayApDung)
              AND Nam = YEAR(@NgayApDung)
              AND TrangThai = N'Đã chốt'
        )
        BEGIN
            ROLLBACK TRANSACTION;
            RAISERROR(N'RB-16: Không được điều chuyển trong kỳ hoa hồng đã chốt.', 16, 1);
            RETURN;
        END;
        IF @MaCNHienTai = @MaCNMoi
        BEGIN
            COMMIT TRANSACTION;
            PRINT N'Nhan vien dang cong tac tai chinh chi nhanh nay; khong co gi thay doi.';
            RETURN 0;
        END;
        IF EXISTS (
            SELECT 1
            FROM dbo.LichHenPT AS lh
            WHERE lh.MaHLV = @MaNV
              AND lh.MaCN = @MaCNHienTai
              AND lh.TrangThai = N'Đã đặt'
              AND lh.ThoiGianBatDau >= @NgayApDung
        )
        BEGIN
            ROLLBACK TRANSACTION;
            RAISERROR(N'RB-18: HLV con lich PT Da dat tai chi nhanh cu tu ngay hieu luc.', 16, 1);
            RETURN;
        END;

        UPDATE dbo.LichSuCongTac
        SET NgayKetThuc = DATEADD(DAY, -1, @NgayApDung)
        WHERE MaNV = @MaNV
          AND NgayKetThuc IS NULL;

        INSERT INTO dbo.LichSuCongTac (MaNV, NgayBatDau, MaCN, NgayKetThuc)
        VALUES (@MaNV, @NgayApDung, @MaCNMoi, NULL);

        /* RB-10/11: neu nhan vien la quan ly chi nhanh, cap nhat phan cong sang CN moi */
        IF EXISTS (SELECT 1 FROM dbo.QuanLyChiNhanh WHERE MaNV = @MaNV)
        BEGIN
            IF EXISTS (SELECT 1 FROM dbo.QuanLyChiNhanh WHERE MaCN = @MaCNMoi AND MaNV <> @MaNV)
            BEGIN
                ROLLBACK TRANSACTION;
                RAISERROR(N'RB-10/11: Chi nhanh dich da co quan ly khac.', 16, 1);
                RETURN;
            END;
            UPDATE dbo.QuanLyChiNhanh SET MaCN = @MaCNMoi WHERE MaNV = @MaNV;
        END;
    COMMIT TRANSACTION;
    SET @DaThayDoi = 1;
    RETURN 0;
END;
GO

/* ---------------------------------------------------------------------
   4) TRG_MucHoaHongPT_AppendOnly (KB-09)
      Chi cho phep them muc moi; khong sua/xoa muc cu (RB-24, RB-27).
   --------------------------------------------------------------------- */
CREATE OR ALTER TRIGGER dbo.TRG_MucHoaHongPT_AppendOnly
ON dbo.MucHoaHongPT
AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted)
    BEGIN
        RAISERROR(N'RB-24/27: MucHoaHongPT chi duoc them moi, khong duoc sua/xoa.', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END;
END;
GO

/* ---------------------------------------------------------------------
   5) TRG_KyHoaHong_KhoaKyChot (KB-09)
      Khoa khong cho them/sua/xoa HoaHongPT cua ky da chot (RB-16, RB-29).
   --------------------------------------------------------------------- */
CREATE OR ALTER TRIGGER dbo.TRG_KyHoaHong_KhoaKyChot
ON dbo.HoaHongPT
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
        SELECT 1
        FROM (
            SELECT Thang, Nam FROM inserted
            UNION ALL
            SELECT Thang, Nam FROM deleted
        ) AS a
        JOIN dbo.KyHoaHong AS k
          ON k.Thang = a.Thang
         AND k.Nam   = a.Nam
        WHERE k.TrangThai = N'Đã chốt'
    )
    BEGIN
        RAISERROR(N'RB-16/29: Ky hoa hong da chot, khong the thay doi HoaHongPT.', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END;
END;
GO

/* 5b) TRG_KyHoaHong_ChanMoKhoa (RB-29)
       Chan sua/mo khoa/xoa ky hoa hong da chot tren dbo.KyHoaHong. */
CREATE OR ALTER TRIGGER dbo.TRG_KyHoaHong_ChanMoKhoa
ON dbo.KyHoaHong
AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted WHERE TrangThai = N'Đã chốt')
    BEGIN
        RAISERROR(N'RB-29: Ky hoa hong da chot, khong duoc sua/mo khoa hoac xoa.', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END;
END;
GO

/* ---------------------------------------------------------------------
   6) sp_TinhHoaHongPT (KB-09)
      - Chi lay buoi PT N'Đã hoàn thành' trong ky [@DauKy, @CuoiKy).
      - Gom theo (MaHLV, NgayDay) va JOIN LichSuCongTac tai ngay buoi day (RB-21).
      - Lay muc co NgayApDung gan nhat nhung khong sau dau thang va cap nhat KyHoaHong (RB-25).
      - Ky Chưa chốt: xoa-ghi lai toan bo, KHONG cong don (RB-28).
      - Khong luu TongHoaHong: tinh SoBuoi * SoTien khi truy van (RB-26).
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.sp_TinhHoaHongPT
    @Thang TINYINT,
    @Nam   SMALLINT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @Thang NOT BETWEEN 1 AND 12 OR @Nam < 2000
    BEGIN
        RAISERROR(N'RB-23: Thang/Nam khong hop le.', 16, 1);
        RETURN;
    END;

    DECLARE @TrangThai NVARCHAR(20),
            @NgayApDung DATE;
    SELECT @TrangThai = k.TrangThai,
           @NgayApDung = k.NgayApDung
    FROM dbo.KyHoaHong AS k
    WHERE k.Thang = @Thang AND k.Nam = @Nam;

    IF @TrangThai IS NULL
    BEGIN
        RAISERROR(N'RB-23: Ky hoa hong chua ton tai.', 16, 1);
        RETURN;
    END;
    IF @TrangThai = N'Đã chốt'
    BEGIN
        RAISERROR(N'RB-29: Ky hoa hong da chot, khong the tinh lai.', 16, 1);
        RETURN;
    END;

    DECLARE @DauKy  DATE = DATEFROMPARTS(@Nam, @Thang, 1);
    DECLARE @CuoiKy DATE = DATEADD(MONTH, 1, @DauKy);

    DECLARE @SoTien DECIMAL(18,0);
    SELECT TOP (1)
           @NgayApDung = m.NgayApDung,
           @SoTien = m.SoTien
    FROM dbo.MucHoaHongPT AS m
    WHERE m.NgayApDung <= @DauKy
    ORDER BY m.NgayApDung DESC;

    IF @SoTien IS NULL
    BEGIN
        RAISERROR(N'RB-25: Chua co muc hoa hong ap dung cho thang nay.', 16, 1);
        RETURN;
    END;

    BEGIN TRANSACTION;
        UPDATE dbo.KyHoaHong
        SET NgayApDung = @NgayApDung
        WHERE Thang = @Thang
          AND Nam = @Nam
          AND TrangThai = N'Chưa chốt';

        DELETE FROM dbo.HoaHongPT
        WHERE Thang = @Thang AND Nam = @Nam;

        ;WITH TheoNgay AS (
            SELECT lh.MaHLV,
                   CAST(lh.ThoiGianBatDau AS DATE) AS NgayDay,
                   COUNT(*) AS SoBuoiNgay
            FROM dbo.LichHenPT AS lh WITH (INDEX(IX_LichHenPT_ThoiGianBatDau_MaHLV))
            WHERE lh.TrangThai = N'Đã hoàn thành'
              AND lh.ThoiGianBatDau >= @DauKy
              AND lh.ThoiGianBatDau <  @CuoiKy
            GROUP BY lh.MaHLV, CAST(lh.ThoiGianBatDau AS DATE)
        )
        INSERT INTO dbo.HoaHongPT
            (MaNV, MaCN, Thang, Nam, SoBuoi)
        SELECT t.MaHLV,
               c.MaCN,
               @Thang,
               @Nam,
               SUM(t.SoBuoiNgay)
        FROM TheoNgay AS t
        JOIN dbo.LichSuCongTac AS c
          ON c.MaNV = t.MaHLV
         AND c.NgayBatDau <= t.NgayDay
         AND (c.NgayKetThuc IS NULL OR c.NgayKetThuc >= t.NgayDay)
        GROUP BY t.MaHLV, c.MaCN
        OPTION (RECOMPILE);

        DECLARE @SoDong INT = @@ROWCOUNT;
        PRINT N'Da tinh ky ' + CAST(@Thang AS NVARCHAR(2)) + N'/' + CAST(@Nam AS NVARCHAR(4))
              + N': ' + CAST(@SoDong AS NVARCHAR(10)) + N' dong HoaHongPT, SoTien/buoi = '
              + CAST(@SoTien AS NVARCHAR(20)) + N' (TongHoaHong tinh khi truy van).';
    COMMIT TRANSACTION;
    RETURN 0;
END;
GO

/* ---------------------------------------------------------------------
   7) sp_ChotKyHoaHong (KB-09)
      Chuyen ky sang Da chot; sau do trigger khoa HoaHongPT cua ky nay.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE dbo.sp_ChotKyHoaHong
    @Thang TINYINT,
    @Nam   SMALLINT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (
        SELECT 1 FROM dbo.KyHoaHong WHERE Thang = @Thang AND Nam = @Nam
    )
    BEGIN
        RAISERROR(N'RB-23/29: Ky hoa hong khong ton tai.', 16, 1);
        RETURN;
    END;

    UPDATE dbo.KyHoaHong
    SET TrangThai = N'Đã chốt'
    WHERE Thang = @Thang
      AND Nam   = @Nam
      AND TrangThai <> N'Đã chốt';

    RETURN 0;
END;
GO

SELECT name, type_desc
FROM sys.objects
WHERE schema_id = SCHEMA_ID(N'dbo')
  AND name IN (N'fn_XacDinhChiNhanhTaiNgay', N'sp_DieuChuyenNhanVien',
               N'sp_TinhHoaHongPT', N'sp_ChotKyHoaHong',
               N'TRG_LichSuCongTac_KhoangCongTac', N'TRG_MucHoaHongPT_AppendOnly',
               N'TRG_KyHoaHong_KhoaKyChot', N'TRG_KyHoaHong_ChanMoKhoa')
ORDER BY type_desc, name;
GO
