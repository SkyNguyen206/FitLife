-- OWNER: ALL (split by module)
/*********************************************************************************
 * File:      00_functions.sql
 * Loại:      Function (4 đối tượng: fn_CoGoiHieuLuc, fn_TraHang_TyLeGiam,
 *            fn_TienIchChoLoaiGoi, fn_SoBuoiPTConLai; nguồn: docs/FitLife_SQL_M2.md mục 1)
 * Schema:    dbo
 * Tác dụng:  Hàm chỉ đọc dùng chung: kiểm quyền vào cổng, lấy tỷ lệ giảm giá theo hạng,
 *            ánh xạ loại gói sang tiện ích, đếm số buổi PT còn lại.
 * Input:     Xem khai báo tham số của từng đối tượng bên dưới
 * Output:    Xem RETURNS của từng đối tượng bên dưới
 * Ghi chú:   fn_CoGoiHieuLuc ép IX_GoiDaMua_Cong bằng index hint để tránh optimizer
 *            chọn quét UQ_GoiDaMua_MaGoiDM_MaHV khi hội viên không có gói còn hiệu lực.
 *            Phụ thuộc: dbo.GoiDaMua, dbo.LichSuHang, dbo.HangThanhVien, dbo.GoiDichVu, dbo.LichHenPT.
 *********************************************************************************/

USE FitLifeHub;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- ============================================
-- Đối tượng: dbo.fn_CoGoiHieuLuc
-- Mục đích: Kiểm tra hội viên có ít nhất một gói còn hiệu lực tại ngày @HomNay (cổng KB-04).
-- Input:     @MaHV INT (mã hội viên), @HomNay DATE (ngày cần kiểm tra hiệu lực)
-- Output:    RETURNS BIT (1 = được vào / có gói còn hiệu lực, 0 = không)
-- Ghi chú:   Hàm chỉ đọc; so sánh hằng TrangThai = N'Còn hiệu lực' và ép
--            WITH (INDEX(IX_GoiDaMua_Cong)) để mọi lượt (kể cả HV không có gói
--            còn hiệu lực) đều seek filtered index thay vì quét UQ_GoiDaMua_MaGoiDM_MaHV.
--            Yêu cầu phiên gọi bật QUOTED_IDENTIFIER ON (sqlcmd dùng -I; mssql/tedious
--            mặc định ON) vì truy cập filtered index.
--            Không kiểm tra NgayBatDau <= @HomNay vì NgayBatDau là ngày lập hóa đơn (RB-39).
--            Theo thiết kế KB-04, usp_QuetQR gọi hàm này (usp_QuetQR không nằm trong nguồn SQL M2).
-- ============================================
CREATE OR ALTER FUNCTION dbo.fn_CoGoiHieuLuc (@MaHV INT, @HomNay DATE)
RETURNS BIT
AS
BEGIN
    -- Bước 1: Kiểm tra tồn tại bản ghi GoiDaMua còn hiệu lực và NgayHetHan >= @HomNay
    RETURN CASE WHEN EXISTS (
        SELECT 1 FROM dbo.GoiDaMua WITH (INDEX(IX_GoiDaMua_Cong))
        WHERE MaHV = @MaHV AND TrangThai = N'Còn hiệu lực' AND NgayHetHan >= @HomNay
    ) THEN 1 ELSE 0 END;
END;
GO

-- ============================================
-- Đối tượng: dbo.fn_TraHang_TyLeGiam
-- Mục đích: Trả về tỷ lệ giảm giá của hạng hiện tại, mặc định 0 nếu không phải hội viên (KB-02).
-- Input:     @MaHV INT (mã hội viên; có thể NULL khi chưa có hội viên)
-- Output:    RETURNS TABLE – 1 dòng: TyLeGiamGia (tỷ lệ giảm giá, mặc định 0)
-- Ghi chú:   Hàm chỉ đọc; lấy hạng có ThoiDiemHieuLuc lớn nhất trong LichSuHang rồi join HangThanhVien.
--            Được gọi bởi dbo.usp_ThanhToan_HoaDon.
-- ============================================
CREATE OR ALTER FUNCTION dbo.fn_TraHang_TyLeGiam (@MaHV INT)
RETURNS TABLE
AS
RETURN
    -- Bước 1: Đọc hạng mới nhất từ LichSuHang, join HangThanhVien để lấy TyLeGiamGia
    SELECT ISNULL((
        SELECT TOP (1) h.TyLeGiamGia
        FROM dbo.LichSuHang AS l
        JOIN dbo.HangThanhVien AS h ON h.MaHang = l.MaHang
        WHERE l.MaHV = @MaHV
        ORDER BY l.ThoiDiemHieuLuc DESC
    ), 0) AS TyLeGiamGia;
GO

-- ============================================
-- Đối tượng: dbo.fn_TienIchChoLoaiGoi
-- Mục đích: Chuyển loại gói thành tên tiện ích dùng đối chiếu với ChiNhanh_TienIch.
-- Input:     @LoaiGoi NVARCHAR(10) (Gym, Yoga, PT 1-1, Spa)
-- Output:    RETURNS NVARCHAR(100) (TenTI: Gym, Yoga, Personal Training, Spa/Sauna; NULL nếu không khớp)
-- Ghi chú:   Hàm chỉ đọc, ánh xạ hằng; giá trị trả về phải khớp TienIch.TenTI.
--            Được gọi bởi dbo.usp_Tao_GoiDaMua.
-- ============================================
CREATE OR ALTER FUNCTION dbo.fn_TienIchChoLoaiGoi (@LoaiGoi NVARCHAR(10))
RETURNS NVARCHAR(100)
AS
BEGIN
    -- Bước 1: Ánh xạ hằng từ LoaiGoi sang TenTI
    RETURN CASE @LoaiGoi
        WHEN N'Gym'    THEN N'Gym'
        WHEN N'Yoga'   THEN N'Yoga'
        WHEN N'PT 1-1' THEN N'Personal Training'
        WHEN N'Spa'    THEN N'Spa/Sauna'
    END;
END;
GO

-- ============================================
-- Đối tượng: dbo.fn_SoBuoiPTConLai
-- Mục đích: Đếm số buổi PT còn lại / có thể đặt dựa trên SoBuoiPT và LichHenPT (KB-06).
-- Input:     @MaGoiDM INT (mã gói đã mua)
-- Output:    RETURNS TABLE – SoBuoiConLai INT (trừ buổi đã hoàn thành),
--            SoBuoiCoTheDat INT (trừ cả buổi đã đặt và đã hoàn thành)
-- Ghi chú:   Hàm chỉ đọc; phụ thuộc dbo.LichHenPT và IX_LichHenPT_GoiDM (tạo trong 02_indexes.sql).
--            Chỉ đếm lịch có TrangThai IN (N'Đã đặt', N'Đã hoàn thành').
--            Theo giả định nguồn: SP đặt lịch phải khóa dòng GoiDaMua (UPDLOCK) rồi mới đếm,
--            để hai phiên không cùng đặt buổi cuối.
-- ============================================
CREATE OR ALTER FUNCTION dbo.fn_SoBuoiPTConLai (@MaGoiDM INT)
RETURNS TABLE
AS
RETURN
    -- Bước 1: Join GoiDaMua -> GoiDichVu -> LichHenPT (Đã đặt / Đã hoàn thành), trừ vào SoBuoiPT
    SELECT g.SoBuoiPT - COUNT(CASE WHEN l.TrangThai = N'Đã hoàn thành' THEN 1 END) AS SoBuoiConLai,
           g.SoBuoiPT - COUNT(l.MaGoiDM) AS SoBuoiCoTheDat
    FROM dbo.GoiDaMua AS dm
    JOIN dbo.GoiDichVu AS g ON g.MaGoi = dm.MaGoi
    LEFT JOIN dbo.LichHenPT AS l
           ON l.MaGoiDM = dm.MaGoiDM AND l.TrangThai IN (N'Đã đặt', N'Đã hoàn thành')
    WHERE dm.MaGoiDM = @MaGoiDM
    GROUP BY g.SoBuoiPT;
GO
