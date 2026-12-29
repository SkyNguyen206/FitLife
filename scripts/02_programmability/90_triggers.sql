-- OWNER: Integrator (or split per module)
/*********************************************************************************
 * File:      90_triggers.sql
 * Loại:      Trigger (7 đối tượng: 5 trigger bảo vệ M2/M4 trg_HoiVien_CamXoa,
 *            trg_GoiDaMua_BaoVe, trg_LichSuHang_BaoVe, trg_LichSuDiem_BaoVe,
 *            trg_GoiDichVu_KhoaThongSo, trg_CheckIn_MotLuotMo và
 *            trg_LichHenPT_ChongTrungLich cho M3)
 * Schema:    dbo
 * Tác dụng:  Chốt chặn cuối: cấm xóa/sửa dữ liệu lịch sử, bảo vệ gói đã mua và thông số gói đã bán.
 * Input:     Bảng ảo inserted / deleted của từng bảng
 * Output:    Không có; ném lỗi 50019 nếu vi phạm
 * Ghi chú:   Tất cả trigger viết theo tập hợp (inserted/deleted), không dùng con trỏ,
 *            xử lý đúng lệnh tác động nhiều dòng. THROW 50019 rollback cả lệnh thao tác.
 *********************************************************************************/

USE FitLifeHub;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- ============================================
-- Đối tượng: dbo.trg_HoiVien_CamXoa
-- Mục đích: Chặn mọi thao tác DELETE trên dbo.HoiVien (RB-50).
-- Input:     Bảng ảo deleted (hàng bị xóa)
-- Output:    Không có; ném lỗi 50019 nếu vi phạm
-- Ghi chú:   AFTER DELETE, theo tập hợp; THROW 50019 rollback cả lệnh thao tác.
-- ============================================
CREATE OR ALTER TRIGGER dbo.trg_HoiVien_CamXoa ON dbo.HoiVien AFTER DELETE
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Kiểm tra tập hợp deleted; nếu có dòng bị xóa thì ném lỗi 50019
    IF EXISTS (SELECT 1 FROM deleted)
        THROW 50019, N'Không được xóa hồ sơ hội viên.', 1;
END;
GO

-- ============================================
-- Đối tượng: dbo.trg_GoiDaMua_BaoVe
-- Mục đích: Chặn DELETE và chặn UPDATE vào mọi cột ngoài TrangThai trên dbo.GoiDaMua (RB-50).
-- Input:     Bảng ảo inserted / deleted (trạng thái trước và sau UPDATE, DELETE)
-- Output:    Không có; ném lỗi 50019 nếu vi phạm
-- Ghi chú:   AFTER UPDATE, DELETE; viết theo tập hợp (EXCEPT giữa inserted và deleted).
--            Cho phép job usp_Job_HetHanGoi đổi TrangThai Còn hiệu lực → Hết hạn.
-- ============================================
CREATE OR ALTER TRIGGER dbo.trg_GoiDaMua_BaoVe ON dbo.GoiDaMua AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Nếu deleted rỗng (không phải UPDATE/DELETE) thì thoát
    IF NOT EXISTS (SELECT 1 FROM deleted) RETURN;

    -- Bước 2: Validate cấm xóa: deleted có dòng nhưng inserted rỗng → lỗi 50019
    IF NOT EXISTS (SELECT 1 FROM inserted)
        THROW 50019, N'Không được xóa gói đã mua.', 1;

    -- Bước 3: Validate chỉ được đổi TrangThai: so sánh tập hợp các cột còn lại giữa inserted và deleted.
    --          Dùng UPDATE() cho PK và HASH JOIN theo PK MaGoiDM để tránh so sánh chéo tập hợp lớn.
    IF UPDATE(MaGoiDM)
        THROW 50019, N'Chỉ được sửa TrangThai.', 1;

    DECLARE @ViPham BIT = 0;
    SELECT TOP (1) @ViPham = 1
    FROM inserted AS i
    JOIN deleted AS d ON d.MaGoiDM = i.MaGoiDM
    WHERE i.NgayBatDau <> d.NgayBatDau
       OR i.NgayHetHan <> d.NgayHetHan
       OR i.MaHV <> d.MaHV
       OR i.MaGoi <> d.MaGoi
       OR i.MaHD <> d.MaHD
       OR i.STT <> d.STT
       OR (i.TrangThai <> d.TrangThai
            AND NOT (d.TrangThai = N'Còn hiệu lực' AND i.TrangThai = N'Hết hạn'))
    OPTION (HASH JOIN);
    IF @ViPham = 1
        THROW 50019, N'Chỉ được sửa TrangThai / chuyển trạng thái không hợp lệ.', 1;
END;
GO

-- ============================================
-- Đối tượng: dbo.trg_LichSuHang_BaoVe
-- Mục đích: Chặn mọi thao tác UPDATE/DELETE trên dbo.LichSuHang (RB-50).
-- Input:     Bảng ảo deleted (hàng bị sửa/xóa)
-- Output:    Không có; ném lỗi 50019 nếu vi phạm
-- Ghi chú:   AFTER UPDATE, DELETE; theo tập hợp. Chỉ cho phép INSERT (đăng ký, nâng/hạ hạng).
-- ============================================
CREATE OR ALTER TRIGGER dbo.trg_LichSuHang_BaoVe ON dbo.LichSuHang AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Kiểm tra tập hợp deleted; nếu có dòng bị sửa hoặc xóa thì ném lỗi 50019
    IF EXISTS (SELECT 1 FROM deleted)
        THROW 50019, N'Lịch sử hạng là bất biến.', 1;
END;
GO

-- ============================================
-- Đối tượng: dbo.trg_LichSuDiem_BaoVe
-- Mục đích: Chặn DELETE, chặn đổi cột điểm và chỉ cho chuyển Còn hạn → Hết hạn (RB-41, RB-50).
-- Input:     Bảng ảo inserted / deleted (trạng thái trước và sau UPDATE, DELETE)
-- Output:    Không có; ném lỗi 50019 nếu vi phạm
-- Ghi chú:   AFTER UPDATE, DELETE; theo tập hợp (EXCEPT + JOIN inserted/deleted).
--            Cho phép usp_Job_HetHanDiem đánh dấu điểm quá hạn.
--            Cần xác nhận: JOIN inserted/deleted theo MaHD có thể không kiểm tra được dòng có MaHD NULL
--            (mã gốc giữ nguyên).
-- ============================================
CREATE OR ALTER TRIGGER dbo.trg_LichSuDiem_BaoVe ON dbo.LichSuDiem AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Nếu deleted rỗng (không phải UPDATE/DELETE) thì thoát
    IF NOT EXISTS (SELECT 1 FROM deleted) RETURN;

    -- Bước 2: Validate cấm xóa sổ điểm → lỗi 50019
    IF NOT EXISTS (SELECT 1 FROM inserted)
        THROW 50019, N'Không được xóa sổ điểm.', 1;

    -- Bước 3: Validate cấm đổi các cột nghiệp vụ (MaHD, MaHV, ThoiDiem, SoDiem)
    --          và chỉ cho phép TrangThaiXet đi một chiều Còn hạn → Hết hạn → lỗi 50019.
    --          Dùng UPDATE() cho cột bất biến và HASH JOIN theo PK MaHD cho trạng thái
    --          để tránh so sánh chéo tập hợp lớn khi job cập nhật hàng loạt.
    IF UPDATE(MaHD) OR UPDATE(MaHV) OR UPDATE(ThoiDiem) OR UPDATE(SoDiem)
        THROW 50019, N'Sổ điểm chỉ được đổi Còn hạn sang Hết hạn.', 1;

    DECLARE @ViPham BIT = 0;
    SELECT TOP (1) @ViPham = 1
    FROM inserted AS i
    JOIN deleted AS d ON d.MaHD = i.MaHD
    WHERE i.TrangThaiXet <> d.TrangThaiXet
      AND NOT (d.TrangThaiXet = N'Còn hạn' AND i.TrangThaiXet = N'Hết hạn')
    OPTION (HASH JOIN);
    IF @ViPham = 1
        THROW 50019, N'Sổ điểm chỉ được đổi Còn hạn sang Hết hạn.', 1;
END;
GO

-- ============================================
-- Đối tượng: dbo.trg_GoiDichVu_KhoaThongSo
-- Mục đích: Chặn đổi loại, thời hạn, số buổi PT của gói đã bán (RB-44).
-- Input:     Bảng ảo inserted / deleted (giá trị trước và sau UPDATE)
-- Output:    Không có; ném lỗi 50019 nếu vi phạm
-- Ghi chú:   AFTER UPDATE; theo tập hợp (JOIN inserted/deleted); ISNULL(..., -1) xử lý SoBuoiPT NULL.
--            Cần xác nhận: phép so sánh <> không bắt trường hợp đổi từ NULL sang giá trị khác
--            ở LoaiGoi/ThoiHan (mã gốc giữ nguyên).
-- ============================================
CREATE OR ALTER TRIGGER dbo.trg_GoiDichVu_KhoaThongSo ON dbo.GoiDichVu AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Validate theo tập hợp: nếu thông số thay đổi VÀ gói đã tồn tại trong GoiDaMua → lỗi 50019
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN deleted AS d ON d.MaGoi = i.MaGoi
        WHERE (i.LoaiGoi <> d.LoaiGoi OR i.ThoiHan <> d.ThoiHan
               OR ISNULL(i.SoBuoiPT, -1) <> ISNULL(d.SoBuoiPT, -1))
          AND EXISTS (SELECT 1 FROM dbo.GoiDaMua AS g WHERE g.MaGoi = i.MaGoi))
        THROW 50019, N'Gói đã bán, không được đổi loại, thời hạn, số buổi.', 1;
END;
GO

-- ============================================
-- Đối tượng: dbo.trg_CheckIn_MotLuotMo
-- Mục đích: Bảo đảm mỗi hội viên chỉ có tối đa 1 lượt CheckIn đang mở (KB-05).
-- Input:     Bảng ảo inserted (các lượt vừa thêm/cập nhật)
-- Output:    Không có; ném lỗi 50020 và rollback nếu vi phạm
-- Ghi chú:   AFTER INSERT, UPDATE; phải dùng trigger vì CheckIn partition theo
--            ThoiGianVao nên không thể tạo unique filtered index chỉ trên MaHV.
-- ============================================
CREATE OR ALTER TRIGGER dbo.trg_CheckIn_MotLuotMo ON dbo.CheckIn AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM inserted WHERE ThoiGianRa IS NULL) RETURN;

    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN dbo.CheckIn AS c
          ON c.MaHV = i.MaHV
         AND c.MaCheckIn <> i.MaCheckIn
        WHERE i.ThoiGianRa IS NULL
          AND c.ThoiGianRa IS NULL
    )
        THROW 50020, N'KB-05: Mỗi hội viên chỉ được có tối đa một lượt CheckIn đang mở.', 1;
END;
GO

-- ============================================
-- Đối tượng: dbo.trg_LichHenPT_ChongTrungLich
-- Mục đích: Chặn lịch PT đang đặt bị giao nhau về thời gian cho cùng HLV.
-- ============================================
CREATE OR ALTER TRIGGER dbo.trg_LichHenPT_ChongTrungLich
ON dbo.LichHenPT
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM inserted WHERE TrangThai = N'Đã đặt' AND MaHLV IS NOT NULL)
        RETURN;

    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN dbo.LichHenPT AS cur
          ON cur.MaHLV = i.MaHLV
         AND cur.MaLichHen <> i.MaLichHen
         AND cur.TrangThai = N'Đã đặt'
        WHERE i.TrangThai = N'Đã đặt'
          AND i.MaHLV IS NOT NULL
          AND i.ThoiGianBatDau < ISNULL(cur.ThoiGianKetThuc, DATEADD(MINUTE, 60, cur.ThoiGianBatDau))
          AND ISNULL(i.ThoiGianKetThuc, DATEADD(MINUTE, 60, i.ThoiGianBatDau)) > cur.ThoiGianBatDau
    )
        THROW 50318, N'KT-05: HLV đã có lịch đặt trùng khung giờ (trigger bảo vệ).', 1;
END;
GO
