IF DB_ID(N'FitLifeHub') IS NULL
    CREATE DATABASE FitLifeHub COLLATE Vietnamese_100_CI_AS;
GO

USE FitLifeHub;
GO
SET NOCOUNT ON;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ---------------------------------------------------------------------
   Type dùng cho usp_ThanhToan_HoaDon (không phải index/partition optimization)
   --------------------------------------------------------------------- */
IF TYPE_ID(N'dbo.tvp_DongHoaDon') IS NULL
    CREATE TYPE dbo.tvp_DongHoaDon AS TABLE (
        STT     SMALLINT    NOT NULL PRIMARY KEY,
        MaSP    INT         NULL,
        MaGoi   INT         NULL,
        SoLuong INT         NOT NULL
    );
GO



/* ---------------------------------------------------------------------
   HangThanhVien
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.HangThanhVien', N'U') IS NULL
CREATE TABLE dbo.HangThanhVien
(
    MaHang        INT           IDENTITY(1,1) NOT NULL,           -- 1=Silver, 2=Gold, 3=Platinum
    TenHang       NVARCHAR(20)  NOT NULL,
    DiemToiThieu  INT           NOT NULL,                       -- Silver = 0
    TyLeGiamGia   DECIMAL(4,3)  NOT NULL,                       -- 0.050 = 5%
    CONSTRAINT PK_HangThanhVien PRIMARY KEY CLUSTERED (MaHang),
    CONSTRAINT UQ_HangThanhVien_TenHang  UNIQUE (TenHang),      -- RB-33
    CONSTRAINT UQ_HangThanhVien_DiemToiThieu UNIQUE (DiemToiThieu), -- RB-33
    CONSTRAINT CK_HangThanhVien_Diem CHECK (DiemToiThieu >= 0), -- RB-40
    CONSTRAINT CK_HangThanhVien_TyLe CHECK (TyLeGiamGia >= 0 AND TyLeGiamGia < 1) -- RB-40
);
GO

/* ---------------------------------------------------------------------
   HoiVien  (RB-31, RB-32, RB-36, RB-47, RB-50)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.HoiVien', N'U') IS NULL
CREATE TABLE dbo.HoiVien
(
    MaHV         INT           IDENTITY(1,1) NOT NULL,
    HoTenHV      NVARCHAR(100) NOT NULL,
    GioiTinh     NVARCHAR(4)   NOT NULL,
    NgaySinh     DATE          NOT NULL,
    CCCD         VARCHAR(12)   NOT NULL,   -- 12 chu so
    SDTHV        VARCHAR(10)   NOT NULL,
    Email        VARCHAR(100)  NULL,
    NgayDangKy   DATE          NOT NULL,
    DiemTichLuy  INT           NOT NULL CONSTRAINT DF_HoiVien_DiemTichLuy DEFAULT (0),
    CONSTRAINT PK_HoiVien PRIMARY KEY CLUSTERED (MaHV),
    CONSTRAINT UQ_HoiVien_CCCD  UNIQUE (CCCD),                  -- RB-32
    CONSTRAINT UQ_HoiVien_SDTHV UNIQUE (SDTHV),                 -- RB-32
    CONSTRAINT CK_HoiVien_HoTen CHECK (LEN(LTRIM(RTRIM(HoTenHV))) > 0),
    CONSTRAINT CK_HoiVien_GioiTinh CHECK (GioiTinh IN (N'Nam', N'Nữ', N'Khác')),   -- RB-36
    CONSTRAINT CK_HoiVien_NgaySinh CHECK (NgaySinh <= CAST(GETDATE() AS DATE)),    -- RB-36
    CONSTRAINT CK_HoiVien_CCCD CHECK (LEN(CCCD) = 12 AND CCCD NOT LIKE '%[^0-9]%'),
    CONSTRAINT CK_HoiVien_SDT  CHECK (LEN(SDTHV) = 10 AND SDTHV NOT LIKE '%[^0-9]%' AND LEFT(SDTHV, 1) = '0'),
    CONSTRAINT CK_HoiVien_Email CHECK (Email IS NULL OR Email LIKE '%_@_%._%'),
    CONSTRAINT CK_HoiVien_NgayDK CHECK (NgayDangKy >= NgaySinh),
    CONSTRAINT CK_HoiVien_Diem CHECK (DiemTichLuy >= 0)         -- RB-47
);
GO

/* ---------------------------------------------------------------------
   LichSuHang  (RB-34, RB-46, RB-50)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.LichSuHang', N'U') IS NULL
CREATE TABLE dbo.LichSuHang
(
    MaHV             INT          NOT NULL,
    ThoiDiemHieuLuc  DATETIME2(3) NOT NULL,
    MaHang           INT          NOT NULL,
    CONSTRAINT PK_LichSuHang PRIMARY KEY CLUSTERED (MaHV, ThoiDiemHieuLuc),   -- RB-34
    CONSTRAINT FK_LichSuHang_HoiVien FOREIGN KEY (MaHV)
        REFERENCES dbo.HoiVien (MaHV) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_LichSuHang_Hang FOREIGN KEY (MaHang)
        REFERENCES dbo.HangThanhVien (MaHang) ON DELETE NO ACTION ON UPDATE NO ACTION
);
GO

/* ---------------------------------------------------------------------
   GoiDichVu  (RB-31, RB-37, RB-38, RB-44)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.GoiDichVu', N'U') IS NULL
CREATE TABLE dbo.GoiDichVu
(
    MaGoi     INT           IDENTITY(1,1) NOT NULL,
    TenGoi    NVARCHAR(100) NOT NULL,
    LoaiGoi   NVARCHAR(10)  NOT NULL,                           -- (Gym, Yoga, PT 1-1, Spa)
    ThoiHan   TINYINT       NOT NULL,                           -- so thang {3, 6, 12}
    SoBuoiPT  SMALLINT      NULL,
    GiaBan    DECIMAL(15,0) NOT NULL,
    CONSTRAINT PK_GoiDichVu PRIMARY KEY CLUSTERED (MaGoi),
    CONSTRAINT UQ_GoiDichVu_TenGoi UNIQUE (TenGoi),             -- RB-31, RB-33
    CONSTRAINT CK_GoiDichVu_Loai CHECK (LoaiGoi IN (N'Gym', N'Yoga', N'PT 1-1', N'Spa')), -- RB-37
    CONSTRAINT CK_GoiDichVu_ThoiHan CHECK (ThoiHan IN (3, 6, 12)),                         -- RB-37
    CONSTRAINT CK_GoiDichVu_Gia CHECK (GiaBan > 0),                                        -- RB-37
    CONSTRAINT CK_GoiDichVu_SoBuoiPT CHECK                                                 -- RB-38
        ( (LoaiGoi = N'PT 1-1' AND SoBuoiPT IS NOT NULL AND SoBuoiPT > 0)
       OR (LoaiGoi <> N'PT 1-1' AND SoBuoiPT IS NULL) )
);
GO

/* ---------------------------------------------------------------------
   SanPham - danh mục sản phẩm bán lẻ (Chương 2.4 / KB-02)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.SanPham', N'U') IS NULL
CREATE TABLE dbo.SanPham
(
    MaSP   INT            IDENTITY(1,1) NOT NULL,
    TenSP  NVARCHAR(150)  NOT NULL,
    GiaBan DECIMAL(15,0)  NOT NULL,
    LoaiSP NVARCHAR(30)   NOT NULL,
    CONSTRAINT PK_SanPham PRIMARY KEY CLUSTERED (MaSP),
    CONSTRAINT CK_SanPham_GiaBan CHECK (GiaBan > 0)
);
GO

/* ---------------------------------------------------------------------
   ChiNhanh (Chương 2.1)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.ChiNhanh', N'U') IS NULL
CREATE TABLE dbo.ChiNhanh
(
    MaCN      INT            NOT NULL,
    TenCN     NVARCHAR(100)  NOT NULL,
    DiaChi    NVARCHAR(200)  NOT NULL,
    SDT       VARCHAR(15)    NOT NULL,
    GioMo     TIME(0)        NOT NULL,
    GioDong   TIME(0)        NOT NULL,
    SucChua   INT            NOT NULL,
    TrangThai NVARCHAR(30)   NOT NULL CONSTRAINT DF_ChiNhanh_TrangThai DEFAULT (N'Đang hoạt động'),
    CONSTRAINT PK_ChiNhanh PRIMARY KEY CLUSTERED (MaCN),
    CONSTRAINT CK_ChiNhanh_GioMoDong CHECK (GioMo < GioDong),
    CONSTRAINT CK_ChiNhanh_SucChua CHECK (SucChua > 0),
    CONSTRAINT CK_ChiNhanh_TrangThai CHECK (TrangThai IN (N'Đang hoạt động', N'Tạm đóng'))
);
GO

/* ---------------------------------------------------------------------
   TonKho - tồn kho sản phẩm theo chi nhánh (Chương 2.4 / KB-02)
   Lưu ý: báo cáo ghi MaCN SMALLINT nhưng ChiNhanh.MaCN là INT => dùng INT để khớp FK cha.
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.TonKho', N'U') IS NULL
CREATE TABLE dbo.TonKho
(
    MaSP       INT NOT NULL,
    MaCN       INT NOT NULL,
    SoLuongTon INT NOT NULL,
    CONSTRAINT PK_TonKho PRIMARY KEY CLUSTERED (MaSP, MaCN),
    CONSTRAINT FK_TonKho_SanPham  FOREIGN KEY (MaSP) REFERENCES dbo.SanPham (MaSP) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_TonKho_ChiNhanh FOREIGN KEY (MaCN) REFERENCES dbo.ChiNhanh (MaCN) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT CK_TonKho_SoLuongTon CHECK (SoLuongTon >= 0)
);
GO

/* ---------------------------------------------------------------------
   TienIch - danh mục tiện ích (Gym, Yoga, Personal Training, Spa/Sauna)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.TienIch', N'U') IS NULL
CREATE TABLE dbo.TienIch
(
    MaTI  INT           IDENTITY(1,1) NOT NULL,
    TenTI NVARCHAR(100) NOT NULL,
    CONSTRAINT PK_TienIch PRIMARY KEY CLUSTERED (MaTI)
);
GO

/* ---------------------------------------------------------------------
   ChiNhanh_TienIch - liên kết ChiNhanh <-> TienIch (n-n)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.ChiNhanh_TienIch', N'U') IS NULL
CREATE TABLE dbo.ChiNhanh_TienIch
(
    MaCN INT NOT NULL,
    MaTI INT NOT NULL,
    CONSTRAINT PK_ChiNhanh_TienIch PRIMARY KEY CLUSTERED (MaCN, MaTI),
    CONSTRAINT FK_ChiNhanh_TienIch_ChiNhanh FOREIGN KEY (MaCN)
        REFERENCES dbo.ChiNhanh (MaCN) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_ChiNhanh_TienIch_TienIch FOREIGN KEY (MaTI)
        REFERENCES dbo.TienIch (MaTI) ON DELETE NO ACTION ON UPDATE NO ACTION
);
GO

/* ---------------------------------------------------------------------
   ThietBi - thiết bị cổng vào (QR reader) theo chi nhánh (Chương 2.3)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.ThietBi', N'U') IS NULL
CREATE TABLE dbo.ThietBi
(
    MaThietBi  VARCHAR(10)   NOT NULL,
    TenThietBi NVARCHAR(100) NOT NULL,
    MaCN       INT           NOT NULL,
    TrangThai  NVARCHAR(20)  NOT NULL CONSTRAINT DF_ThietBi_TrangThai DEFAULT (N'Hoạt động'),
    CONSTRAINT PK_ThietBi PRIMARY KEY CLUSTERED (MaThietBi),
    CONSTRAINT UQ_ThietBi_MaThietBi_MaCN UNIQUE (MaThietBi, MaCN),
    CONSTRAINT UQ_ThietBi_MaCN_TenThietBi UNIQUE (MaCN, TenThietBi),
    CONSTRAINT FK_ThietBi_ChiNhanh FOREIGN KEY (MaCN)
        REFERENCES dbo.ChiNhanh (MaCN) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT CK_ThietBi_TrangThai CHECK (TrangThai IN (N'Hoạt động', N'Bảo trì', N'Ngừng hoạt động'))
);
GO

/* ---------------------------------------------------------------------
   NhanVien (Chương 2.1)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.NhanVien', N'U') IS NULL
CREATE TABLE dbo.NhanVien
(
    MaNV       INT            NOT NULL,
    HoTen      NVARCHAR(100)  NOT NULL,
    SDT        VARCHAR(15)    NOT NULL,
    LuongCoBan DECIMAL(18,0)  NOT NULL,
    TrangThai  NVARCHAR(20)   NOT NULL CONSTRAINT DF_NhanVien_TrangThai DEFAULT (N'Đang làm'),
    ChucVu     NVARCHAR(30)   NOT NULL,
    CONSTRAINT PK_NhanVien PRIMARY KEY CLUSTERED (MaNV),
    CONSTRAINT CK_NhanVien_LuongCoBan CHECK (LuongCoBan > 0),
    CONSTRAINT CK_NhanVien_TrangThai CHECK (TrangThai IN (N'Đang làm', N'Đã nghỉ')),
    CONSTRAINT CK_NhanVien_ChucVu CHECK (ChucVu IN (N'HLV', N'Lễ tân', N'Quản lý chi nhánh', N'Nhân viên bán hàng'))
);
GO

/* ---------------------------------------------------------------------
   HLV - vai trò huấn luyện viên (bảng con của NhanVien, Chương 2.1)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.HLV', N'U') IS NULL
CREATE TABLE dbo.HLV
(
    MaNV INT NOT NULL,
    CONSTRAINT PK_HLV PRIMARY KEY CLUSTERED (MaNV),
    CONSTRAINT FK_HLV_NhanVien FOREIGN KEY (MaNV)
        REFERENCES dbo.NhanVien (MaNV) ON DELETE NO ACTION ON UPDATE NO ACTION
);
GO

/* ---------------------------------------------------------------------
   LeTan - vai trò lễ tân (bảng con của NhanVien)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.LeTan', N'U') IS NULL
CREATE TABLE dbo.LeTan
(
    MaNV INT NOT NULL,
    CONSTRAINT PK_LeTan PRIMARY KEY CLUSTERED (MaNV),
    CONSTRAINT FK_LeTan_NhanVien FOREIGN KEY (MaNV)
        REFERENCES dbo.NhanVien (MaNV) ON DELETE NO ACTION ON UPDATE NO ACTION
);
GO

/* ---------------------------------------------------------------------
   QuanLyChiNhanh - vai trò quản lý chi nhánh (bảng con của NhanVien)
   Mỗi chi nhánh chỉ có 1 quản lý (UNIQUE MaCN).
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.QuanLyChiNhanh', N'U') IS NULL
CREATE TABLE dbo.QuanLyChiNhanh
(
    MaNV INT NOT NULL,
    MaCN INT NOT NULL,
    CONSTRAINT PK_QuanLyChiNhanh PRIMARY KEY CLUSTERED (MaNV),
    CONSTRAINT UQ_QuanLyChiNhanh_MaCN UNIQUE (MaCN),
    CONSTRAINT FK_QuanLyChiNhanh_NhanVien FOREIGN KEY (MaNV)
        REFERENCES dbo.NhanVien (MaNV) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_QuanLyChiNhanh_ChiNhanh FOREIGN KEY (MaCN)
        REFERENCES dbo.ChiNhanh (MaCN) ON DELETE NO ACTION ON UPDATE NO ACTION
);
GO

/* ---------------------------------------------------------------------
   NhanVienBanHang - vai trò bán hàng (bảng con của NhanVien)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.NhanVienBanHang', N'U') IS NULL
CREATE TABLE dbo.NhanVienBanHang
(
    MaNV INT NOT NULL,
    CONSTRAINT PK_NhanVienBanHang PRIMARY KEY CLUSTERED (MaNV),
    CONSTRAINT FK_NhanVienBanHang_NhanVien FOREIGN KEY (MaNV)
        REFERENCES dbo.NhanVien (MaNV) ON DELETE NO ACTION ON UPDATE NO ACTION
);
GO

/* ---------------------------------------------------------------------
   LichSuCongTac - lịch sử công tác nhân viên theo chi nhánh (Chương 2.1)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.LichSuCongTac', N'U') IS NULL
CREATE TABLE dbo.LichSuCongTac
(
    MaNV        INT  NOT NULL,
    NgayBatDau  DATE NOT NULL,
    MaCN        INT  NOT NULL,
    NgayKetThuc DATE NULL,
    CONSTRAINT PK_LichSuCongTac PRIMARY KEY CLUSTERED (MaNV, NgayBatDau),
    CONSTRAINT FK_LichSuCongTac_NhanVien FOREIGN KEY (MaNV)
        REFERENCES dbo.NhanVien (MaNV) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_LichSuCongTac_ChiNhanh FOREIGN KEY (MaCN)
        REFERENCES dbo.ChiNhanh (MaCN) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT CK_LichSuCongTac_Ngay CHECK (NgayKetThuc IS NULL OR NgayKetThuc >= NgayBatDau)
);
GO

/* ---------------------------------------------------------------------
   MucHoaHongPT - mức hoa hồng PT theo ngày áp dụng (Chương 2.1, append-only)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.MucHoaHongPT', N'U') IS NULL
CREATE TABLE dbo.MucHoaHongPT
(
    NgayApDung DATE          NOT NULL,
    SoTien     DECIMAL(18,0) NOT NULL,
    CONSTRAINT PK_MucHoaHongPT PRIMARY KEY CLUSTERED (NgayApDung),
    CONSTRAINT CK_MucHoaHongPT_SoTien CHECK (SoTien > 0)
);
GO

/* ---------------------------------------------------------------------
   KyHoaHong - kỳ chốt hoa hồng (Chương 2.1)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.KyHoaHong', N'U') IS NULL
CREATE TABLE dbo.KyHoaHong
(
    Thang       TINYINT       NOT NULL,
    Nam         SMALLINT      NOT NULL,
    TrangThai   NVARCHAR(20)  NOT NULL CONSTRAINT DF_KyHoaHong_TrangThai DEFAULT (N'Chưa chốt'),
    NgayTinh    DATETIME2(0)  NULL,
    CONSTRAINT PK_KyHoaHong PRIMARY KEY CLUSTERED (Thang, Nam),
    CONSTRAINT CK_KyHoaHong_Thang CHECK (Thang BETWEEN 1 AND 12),
    CONSTRAINT CK_KyHoaHong_TrangThai CHECK (TrangThai IN (N'Chưa chốt', N'Đã chốt'))
);
GO

/* ---------------------------------------------------------------------
   HoaHongPT - hoa hồng PT theo kỳ/chi nhánh (Chương 2.1)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.HoaHongPT', N'U') IS NULL
CREATE TABLE dbo.HoaHongPT
(
    MaHLV            INT           NOT NULL,
    MaCN             INT           NOT NULL,
    Thang            TINYINT       NOT NULL,
    Nam              SMALLINT      NOT NULL,
    SoBuoiHoanThanh  INT           NOT NULL CONSTRAINT DF_HoaHongPT_SoBuoiHoanThanh DEFAULT (0),
    MucHoaHongApDung DECIMAL(18,0) NOT NULL,
    CONSTRAINT PK_HoaHongPT PRIMARY KEY CLUSTERED (MaHLV, MaCN, Thang, Nam),
    CONSTRAINT FK_HoaHongPT_HLV FOREIGN KEY (MaHLV)
        REFERENCES dbo.HLV (MaNV) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_HoaHongPT_ChiNhanh FOREIGN KEY (MaCN)
        REFERENCES dbo.ChiNhanh (MaCN) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_HoaHongPT_KyHoaHong FOREIGN KEY (Thang, Nam)
        REFERENCES dbo.KyHoaHong (Thang, Nam) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT CK_HoaHongPT_SoBuoiHoanThanh CHECK (SoBuoiHoanThanh >= 0),
    CONSTRAINT CK_HoaHongPT_MucHoaHongApDung CHECK (MucHoaHongApDung >= 0)
);
GO

/* ---------------------------------------------------------------------
   HoaDon (Chương 2.4)
   Lưu ý: báo cáo ghi MaCN SMALLINT nhưng ChiNhanh.MaCN là INT => dùng INT để khớp FK cha.
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.HoaDon', N'U') IS NULL
CREATE TABLE dbo.HoaDon
(
    MaHD                INT           IDENTITY(1,1) NOT NULL,
    NgayLap             DATE          NOT NULL,
    MaNVLap             INT           NOT NULL,
    MaHV                INT           NULL,
    MaCN                INT           NOT NULL,
    GiamGia             DECIMAL(15,0) NOT NULL CONSTRAINT DF_HoaDon_GiamGia DEFAULT (0),
    HinhThucThanhToan   NVARCHAR(20)  NOT NULL,
    CONSTRAINT PK_HoaDon PRIMARY KEY CLUSTERED (MaHD),
    CONSTRAINT FK_HoaDon_NhanVien FOREIGN KEY (MaNVLap) REFERENCES dbo.NhanVien (MaNV) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_HoaDon_HoiVien  FOREIGN KEY (MaHV)    REFERENCES dbo.HoiVien (MaHV) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_HoaDon_ChiNhanh FOREIGN KEY (MaCN)    REFERENCES dbo.ChiNhanh (MaCN) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT CK_HoaDon_GiamGia CHECK (GiamGia >= 0),
    CONSTRAINT CK_HoaDon_HTTT CHECK (HinhThucThanhToan IN (N'Tiền mặt', N'VNPay', N'Thẻ'))
);
GO

/* ---------------------------------------------------------------------
   ChiTietHoaDon (Chương 2.4)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.ChiTietHoaDon', N'U') IS NULL
CREATE TABLE dbo.ChiTietHoaDon
(
    MaHD        INT           NOT NULL,
    STT         SMALLINT      NOT NULL,
    DonGia      DECIMAL(15,0) NOT NULL,
    SoLuong     INT           NOT NULL,
    ThoiGianLap DATETIME2(0)  NOT NULL,
    CONSTRAINT PK_ChiTietHoaDon PRIMARY KEY CLUSTERED (MaHD, STT),
    CONSTRAINT FK_ChiTietHoaDon_HoaDon FOREIGN KEY (MaHD) REFERENCES dbo.HoaDon (MaHD) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT CK_ChiTietHoaDon_DonGia CHECK (DonGia >= 0),
    CONSTRAINT CK_ChiTietHoaDon_SoLuong CHECK (SoLuong > 0)
);
GO

/* ---------------------------------------------------------------------
   ChiTietHoaDonGoi (Chương 2.4)
   Lưu ý: báo cáo ghi MaGoi SMALLINT nhưng GoiDichVu.MaGoi là INT => dùng INT để khớp FK cha.
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.ChiTietHoaDonGoi', N'U') IS NULL
CREATE TABLE dbo.ChiTietHoaDonGoi
(
    MaHD   INT      NOT NULL,
    STT    SMALLINT NOT NULL,
    MaGoi  INT      NOT NULL,
    CONSTRAINT PK_ChiTietHoaDonGoi PRIMARY KEY CLUSTERED (MaHD, STT),
    CONSTRAINT FK_CTHDGoi_CTHD FOREIGN KEY (MaHD, STT) REFERENCES dbo.ChiTietHoaDon (MaHD, STT) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_CTHDGoi_Goi  FOREIGN KEY (MaGoi) REFERENCES dbo.GoiDichVu (MaGoi) ON DELETE NO ACTION ON UPDATE NO ACTION
    -- [CHUA VIET - file 02] RB-43: dong goi phai co SoLuong = 1.
    -- [CHUA VIET - file 02] RB-42: HoaDon co dong goi thi MaHV NOT NULL.
);
GO

/* ---------------------------------------------------------------------
   ChiTietHoaDonSP - dòng hóa đơn sản phẩm (KB-02, bán lẻ)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.ChiTietHoaDonSP', N'U') IS NULL
CREATE TABLE dbo.ChiTietHoaDonSP
(
    MaHD  INT      NOT NULL,
    STT   SMALLINT NOT NULL,
    MaSP  INT      NOT NULL,
    CONSTRAINT PK_ChiTietHoaDonSP PRIMARY KEY CLUSTERED (MaHD, STT),
    CONSTRAINT FK_ChiTietHoaDonSP_CTHD FOREIGN KEY (MaHD, STT)
        REFERENCES dbo.ChiTietHoaDon (MaHD, STT) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_ChiTietHoaDonSP_SanPham FOREIGN KEY (MaSP)
        REFERENCES dbo.SanPham (MaSP) ON DELETE NO ACTION ON UPDATE NO ACTION
);
GO


/* ---------------------------------------------------------------------
   GoiDaMua  (RB-35, RB-39, RB-42, RB-45, RB-49, RB-50, RB-115)
             -- phi chuan hoa co chu dich (1NF)
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.GoiDaMua', N'U') IS NULL
CREATE TABLE dbo.GoiDaMua
(
    MaGoiDM     INT           IDENTITY(1,1) NOT NULL,
    NgayBatDau  DATE          NOT NULL,
    NgayHetHan  DATE          NOT NULL,
    TrangThai   NVARCHAR(12)  NOT NULL
        CONSTRAINT DF_GoiDaMua_TrangThai DEFAULT (N'Còn hiệu lực'),
    SoBuoiConLai SMALLINT     NULL,                              -- D25: chi PT 1-1 = SoBuoiPT; con lai NULL
    MaHV        INT           NOT NULL,
    MaGoi       INT           NOT NULL,
    MaHD        INT           NOT NULL,
    STT         SMALLINT      NOT NULL,
    CONSTRAINT PK_GoiDaMua PRIMARY KEY CLUSTERED (MaGoiDM),
    CONSTRAINT UQ_GoiDaMua_MaGoiDM_MaHV UNIQUE (MaGoiDM, MaHV),          -- D09
    CONSTRAINT UQ_GoiDaMua_MaHD_STT     UNIQUE (MaHD, STT),              -- RB-35
    CONSTRAINT CK_GoiDaMua_TrangThai CHECK (TrangThai IN (N'Còn hiệu lực', N'Hết hạn')), -- RB-39
    CONSTRAINT CK_GoiDaMua_Ngay CHECK (NgayHetHan > NgayBatDau),
    CONSTRAINT CK_GoiDaMua_SoBuoiConLai CHECK (SoBuoiConLai IS NULL OR SoBuoiConLai >= 0),   -- RB-115
    CONSTRAINT FK_GoiDaMua_HoiVien FOREIGN KEY (MaHV)
        REFERENCES dbo.HoiVien (MaHV) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_GoiDaMua_GoiDichVu FOREIGN KEY (MaGoi)
        REFERENCES dbo.GoiDichVu (MaGoi) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_GoiDaMua_CTHDGoi FOREIGN KEY (MaHD, STT)
        REFERENCES dbo.ChiTietHoaDonGoi (MaHD, STT) ON DELETE NO ACTION ON UPDATE NO ACTION
);
GO

/* ---------------------------------------------------------------------
   LichSuDiem  (RB-35, RB-41, RB-47, RB-50) -- so cai append-only
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.LichSuDiem', N'U') IS NULL
CREATE TABLE dbo.LichSuDiem
(
    MaHD          INT          NOT NULL,
    MaHV          INT          NOT NULL,
    ThoiDiem      DATETIME2(0) NOT NULL,
    SoDiem        INT          NOT NULL,
    TrangThaiXet  NVARCHAR(10) NOT NULL
        CONSTRAINT DF_LichSuDiem_TrangThaiXet DEFAULT (N'Còn hạn'),
    CONSTRAINT PK_LichSuDiem PRIMARY KEY CLUSTERED (MaHD),
    CONSTRAINT CK_LichSuDiem_SoDiem CHECK (SoDiem > 0),                                  -- RB-35, RB-41
    CONSTRAINT CK_LichSuDiem_TrangThai CHECK (TrangThaiXet IN (N'Còn hạn', N'Hết hạn')), -- RB-41
    CONSTRAINT FK_LichSuDiem_HoaDon FOREIGN KEY (MaHD)
        REFERENCES dbo.HoaDon (MaHD) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_LichSuDiem_HoiVien FOREIGN KEY (MaHV)
        REFERENCES dbo.HoiVien (MaHV) ON DELETE NO ACTION ON UPDATE NO ACTION
);
GO

/* ---------------------------------------------------------------------
   LichHenPT - lịch hẹn PT (Chương 2.3 / KB-06) - BASE (không partition)
   Ghi chú: Ch2 yêu cầu FK (MaGoiDM,MaHV)->GoiDaMua(MaGoiDM,MaHV); FK HLV dùng HLV(MaNV) (bảng con NhanVien).
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.LichHenPT', N'U') IS NULL
CREATE TABLE dbo.LichHenPT
(
    MaLichHen      BIGINT        IDENTITY(1,1) NOT NULL,
    MaHV           INT           NOT NULL,
    MaGoiDM        INT           NOT NULL,
    MaHLV          INT           NOT NULL,
    MaCN           INT           NOT NULL,
    ThoiGianBatDau DATETIME2(3)  NOT NULL,
    TrangThai      NVARCHAR(20)  NOT NULL CONSTRAINT DF_LichHenPT_TrangThai DEFAULT (N'Đã đặt'),
    CONSTRAINT PK_LichHenPT PRIMARY KEY CLUSTERED (MaLichHen),
    CONSTRAINT FK_LichHenPT_HoiVien  FOREIGN KEY (MaHV)        REFERENCES dbo.HoiVien (MaHV) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_LichHenPT_GoiDaMua FOREIGN KEY (MaGoiDM, MaHV) REFERENCES dbo.GoiDaMua (MaGoiDM, MaHV) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_LichHenPT_HLV      FOREIGN KEY (MaHLV)       REFERENCES dbo.HLV (MaNV) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_LichHenPT_ChiNhanh FOREIGN KEY (MaCN)        REFERENCES dbo.ChiNhanh (MaCN) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT CK_LichHenPT_TrangThai CHECK (TrangThai IN (N'Đã đặt', N'Đã hoàn thành', N'Hủy'))
);
GO

/* ---------------------------------------------------------------------
   DanhGiaHLV - đánh giá HLV theo lịch hẹn (Chương 2.3 / KB-07) - BASE
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.DanhGiaHLV', N'U') IS NULL
CREATE TABLE dbo.DanhGiaHLV
(
    MaDG        BIGINT         IDENTITY(1,1) NOT NULL,
    MaLichHen   BIGINT         NOT NULL,
    DiemDanhGia TINYINT        NOT NULL,
    NhanXet     NVARCHAR(500)  NULL,
    NgayDG      DATETIME2(3)   NOT NULL CONSTRAINT DF_DanhGiaHLV_NgayDG DEFAULT (SYSDATETIME()),
    CONSTRAINT PK_DanhGiaHLV PRIMARY KEY CLUSTERED (MaDG),
    CONSTRAINT FK_DanhGiaHLV_LichHenPT FOREIGN KEY (MaLichHen) REFERENCES dbo.LichHenPT (MaLichHen) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT CK_DanhGiaHLV_Diem CHECK (DiemDanhGia BETWEEN 1 AND 5)
);
GO

/* ---------------------------------------------------------------------
   CheckIn - log quét QR vào/ra (Chương 2.3 / KB-05) - BASE (không partition)
   Dùng để đo hiệu suất baseline; bản tối ưu partition nằm ở 03_partition_checkin.sql.
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'dbo.CheckIn', N'U') IS NULL
CREATE TABLE dbo.CheckIn
(
    MaCheckIn   BIGINT        IDENTITY(1,1) NOT NULL,
    MaHV        INT           NOT NULL,
    MaThietBi   VARCHAR(10)   NOT NULL,
    MaCN        INT           NOT NULL,
    ThoiGianVao DATETIME2(3)  NOT NULL CONSTRAINT DF_CheckIn_ThoiGianVao DEFAULT (SYSUTCDATETIME()),
    ThoiGianRa  DATETIME2(3)  NULL,
    CONSTRAINT PK_CheckIn PRIMARY KEY CLUSTERED (MaCheckIn, ThoiGianVao),
    CONSTRAINT FK_CheckIn_HoiVien FOREIGN KEY (MaHV)
        REFERENCES dbo.HoiVien (MaHV) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT FK_CheckIn_ThietBi FOREIGN KEY (MaThietBi, MaCN)
        REFERENCES dbo.ThietBi (MaThietBi, MaCN) ON DELETE NO ACTION ON UPDATE NO ACTION,
    CONSTRAINT CK_CheckIn_ThoiGian CHECK (ThoiGianRa IS NULL OR ThoiGianRa > ThoiGianVao)
);
GO

/* ============================================================
   SAN PHAM - Danh muc san pham ban le
   ============================================================ */
IF OBJECT_ID(N'dbo.SanPham', N'U') IS NULL
CREATE TABLE dbo.SanPham
(
    MaSP   INT IDENTITY(1,1) NOT NULL,
    TenSP  NVARCHAR(150) NOT NULL,
    GiaBan DECIMAL(15,0) NOT NULL,
    LoaiSP NVARCHAR(30) NOT NULL,

    CONSTRAINT PK_SanPham PRIMARY KEY CLUSTERED (MaSP),
    CONSTRAINT CK_SanPham_GiaBan CHECK (GiaBan > 0)
);
GO


/* ============================================================
   TON KHO - So luong san pham tai tung chi nhanh
   ============================================================ */
IF OBJECT_ID(N'dbo.TonKho', N'U') IS NULL
CREATE TABLE dbo.TonKho
(
    MaSP       INT NOT NULL,
    MaCN       INT NOT NULL,
    SoLuongTon INT NOT NULL,

    CONSTRAINT PK_TonKho PRIMARY KEY CLUSTERED (MaSP, MaCN),

    CONSTRAINT FK_TonKho_SanPham
        FOREIGN KEY (MaSP)
        REFERENCES dbo.SanPham(MaSP),

    CONSTRAINT FK_TonKho_ChiNhanh
        FOREIGN KEY (MaCN)
        REFERENCES dbo.ChiNhanh(MaCN),

    CONSTRAINT CK_TonKho_SoLuongTon
        CHECK (SoLuongTon >= 0)
);
GO


/* ============================================================
   CHI TIET HOA DON SAN PHAM - Dong san pham trong hoa don
   ============================================================ */
IF OBJECT_ID(N'dbo.ChiTietHoaDonSP', N'U') IS NULL
CREATE TABLE dbo.ChiTietHoaDonSP
(
    MaHD INT NOT NULL,
    STT  SMALLINT NOT NULL,
    MaSP INT NOT NULL,

    CONSTRAINT PK_ChiTietHoaDonSP
        PRIMARY KEY CLUSTERED (MaHD, STT),

    CONSTRAINT FK_ChiTietHoaDonSP_CTHD
        FOREIGN KEY (MaHD, STT)
        REFERENCES dbo.ChiTietHoaDon(MaHD, STT),

    CONSTRAINT FK_ChiTietHoaDonSP_SanPham
        FOREIGN KEY (MaSP)
        REFERENCES dbo.SanPham(MaSP)
);
GO