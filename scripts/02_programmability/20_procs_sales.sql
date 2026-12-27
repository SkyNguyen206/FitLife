-- OWNER: Thao
/*********************************************************************************
 * File:      20_procs_sales.sql
 * Loại:      Stored Procedure (bán hàng, tồn kho, hóa đơn, báo cáo)
 * Schema:    dbo
 * Tác dụng:  Lập hóa đơn bán lẻ / bán gói / hỗn hợp, trừ tồn kho, tạo gói đã mua và ghi điểm trong cùng transaction (KB-02).
 * Input:     @MaNVLap INT, @MaCN INT, @Dong dbo.tvp_DongHoaDon READONLY,
 *            @HinhThucThanhToan NVARCHAR(20), @ThanhToanThanhCong BIT, @MaHV INT,
 *            thông tin khách mới (@HoTenHV, @GioiTinh, @NgaySinh, @CCCD, @SDTHV, @Email), @Now DATETIME2(3)
 * Output:    @MaHD INT, @TongTienHang DECIMAL(18,0), @GiamGia DECIMAL(18,0), @SoTienThanhToan DECIMAL(18,0)
 * Ghi chú:   Procedure gốc; SET XACT_ABORT ON; tự BEGIN TRAN / COMMIT / ROLLBACK.
 *            Thứ tự khóa: HoiVien → hóa đơn → TonKho theo MaSP tăng dần → gói, điểm.
 *            Deadlock (1205) thử lại tối đa 3 lần; lỗi 50004, 50006, 50010, 50014, 50017, 50018.
 *            Gọi fn_TraHang_TyLeGiam (00_functions.sql) và 3 proc con (10_procs_membership.sql).
 *********************************************************************************/
/*
 * DANH SÁCH STORED PROCEDURE:
 *   1. usp_Them_SanPham                 - Thêm sản phẩm mới.
 *   2. usp_CapNhat_SanPham              - Cập nhật thông tin sản phẩm.
 *   3. usp_TraCuu_DanhSachSanPham       - Tra cứu danh sách sản phẩm.
 *   4. usp_TimKiem_SanPham              - Tìm kiếm sản phẩm.
 *   5. usp_TraCuu_GiaBanSanPham         - Tra cứu giá bán sản phẩm.
 *   6. usp_TraCuu_TonKho                - Tra cứu tồn kho theo chi nhánh.
 *   7. usp_KiemTra_TonKho               - Kiểm tra số lượng tồn trước khi bán.
 *   8. usp_ThanhToan_HoaDon             - Thanh toán và lập hóa đơn.
 *   9. usp_TinhTongTienHoaDon           - Tính tổng tiền hóa đơn.
 *  10. usp_TraCuu_HoaDon                - Tra cứu hóa đơn.
 *  11. usp_TraCuu_ChiTietHoaDon         - Tra cứu chi tiết hóa đơn.
 *  12. usp_BaoCao_DoanhThu              - Báo cáo doanh thu.
 *  13. usp_ThongKe_SanPhamBanChay       - Thống kê sản phẩm bán chạy.
 *  14. usp_BaoCao_TonKho                - Báo cáo tồn kho.
 *  15. usp_BaoCao_TyLeLapDay            - Tỷ lệ lấp đầy theo khung giờ (DM-15).
 *  16. usp_TongHop_DoanhThu             - Nạp lại bảng tổng hợp doanh thu.
 *  17. usp_Job_TongHopLapDay            - Nạp bảng tổng hợp lấp đầy theo giờ.
 *  18. usp_DoiSoat_DoanhThu             - Đối soát tổng hợp với hóa đơn gốc.
 *
 * NGUYÊN TẮC XỬ LÝ:
 *   - Thanh toán thất bại: không ghi hóa đơn và không trừ tồn kho.
 *   - Thanh toán thành công: các thao tác ghi dữ liệu nằm trong cùng transaction.
 *   - Tồn kho chỉ giảm theo số lượng sản phẩm thực tế được bán.
 *   - Dòng gói dịch vụ không làm thay đổi tồn kho.
 *   - Đơn giá được lưu tại thời điểm lập hóa đơn.
 *   - TongTienHang và SoTienThanhToan là giá trị dẫn xuất, không lưu thành cột.
 *   - Không xóa sản phẩm đã phát sinh giao dịch.
 *
 * PROCEDURE / FUNCTION PHỤ THUỘC:
 *   - dbo.usp_DangKy_HV
 *   - dbo.usp_Tao_GoiDaMua
 *   - dbo.usp_Loyalty_GhiDiem
 *   - dbo.fn_TraHang_TyLeGiam
 *
 * FILE LIÊN QUAN:
 *   - 00_functions.sql
 *   - 02_indexes.sql
 *   - 10_procs_membership.sql
 *   - 90_triggers.sql
 *
 * LƯU Ý:
 *   - CI-25, CI-26, CI-27 và CI-29 được xử lý trong usp_ThanhToan_HoaDon.
 *   - CI-22 chưa triển khai do lược đồ hiện tại chưa có thuộc tính hoặc bảng
 *     lưu trạng thái ngừng kinh doanh sản phẩm.
*/

USE FitLifeHub;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- ============================================
-- Đối tượng: dbo.usp_ThanhToan_HoaDon
-- Mục đích: Thanh toán hóa đơn nguyên tử: hội viên, giá/giảm giá, tồn kho, gói đã mua, điểm tích lũy.
-- Input:     @MaNVLap INT (mã nhân viên lập hóa đơn), @MaCN INT (mã chi nhánh),
--            @Dong dbo.tvp_DongHoaDon READONLY (bảng dòng hóa đơn: STT, MaSP, MaGoi, SoLuong),
--            @HinhThucThanhToan NVARCHAR(20) (Tiền mặt / VNPay / Thẻ),
--            @ThanhToanThanhCong BIT (0 = không ghi gì),
--            @MaHV INT (mã hội viên, NULL nếu khách mới/mua lẻ),
--            @HoTenHV NVARCHAR(100), @GioiTinh NVARCHAR(4), @NgaySinh DATE,
--            @CCCD VARCHAR(12), @SDTHV VARCHAR(10), @Email VARCHAR(100) (thông tin khách mới),
--            @Now DATETIME2(3) (thời điểm lập hóa đơn, NULL = SYSDATETIME())
-- Output:    @MaHD INT (mã hóa đơn), @TongTienHang DECIMAL(18,0) (tổng trước giảm giá),
--            @GiamGia DECIMAL(18,0) (tiền giảm theo hạng), @SoTienThanhToan DECIMAL(18,0) (tổng sau giảm)
-- Ghi chú:   Thử lại tối đa 3 lần khi deadlock (1205), chờ 50 ms/lần; @HV được đặt lại từ @MaHV
--            vì hồ sơ mới đã bị rollback. Cần xác nhận: khi @ThanhToanThanhCong = 0, procedure
--            RETURN 1 mà không gán các tham số OUTPUT (giữ NULL mặc định) – mã gốc giữ nguyên.
/*
- Không coi thanh toán thất bại là thành công.
- Kiểm tra cả trường hợp hình thức thanh toán NULL.
- Bỏ quy tắc cấm hai gói cùng loại trong một hóa đơn vì chưa thấy quy tắc này trong RB.
- Kiểm tra nhân viên và chi nhánh trong transaction.
- Đặt lại đầy đủ biến khi thử lại deadlock.
- Giữ nguyên việc giảm tồn kho theo thứ tự MaSP tăng dần.
- Giữ nguyên cách gọi ba procedure nghiệp vụ hội viên.
*/
-- ============================================
CREATE OR ALTER PROCEDURE dbo.usp_ThanhToan_HoaDon
    @MaNVLap INT,
    @MaCN INT,
    @Dong dbo.tvp_DongHoaDon READONLY,
    @HinhThucThanhToan NVARCHAR(20),
    @ThanhToanThanhCong BIT,
    @MaHV INT = NULL,
    @HoTenHV NVARCHAR(100) = NULL,
    @GioiTinh NVARCHAR(4) = NULL,
    @NgaySinh DATE = NULL,
    @CCCD VARCHAR(12) = NULL,
    @SDTHV VARCHAR(10) = NULL,
    @Email VARCHAR(100) = NULL,
    @Now DATETIME2(3) = NULL,
    @MaHD INT = NULL OUTPUT,
    @TongTienHang DECIMAL(18,0) = NULL OUTPUT,
    @GiamGia DECIMAL(18,0) = NULL OUTPUT,
    @SoTienThanhToan DECIMAL(18,0) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    -- Bước 1: Khởi tạo thời điểm lập hóa đơn.
    -- Nếu không truyền @Now thì sử dụng thời điểm hiện tại của hệ thống.
    SET @Now = ISNULL(@Now, SYSDATETIME());

    DECLARE @HomNay DATE = CAST(@Now AS DATE);

    -- Bước 2: Khởi tạo các tham số OUTPUT.
    -- Đảm bảo kết quả không giữ lại giá trị từ lần thực thi trước.
    SELECT
        @MaHD = NULL,
        @TongTienHang = NULL,
        @GiamGia = NULL,
        @SoTienThanhToan = NULL;

    -- Bước 3: Kiểm tra kết quả thanh toán.
    -- Nếu thanh toán thất bại hoặc chưa được xác nhận thì không ghi dữ liệu.
    IF ISNULL(@ThanhToanThanhCong, 0) = 0
        RETURN 1;

    -- Bước 4: Kiểm tra dữ liệu đầu vào của hóa đơn.
    -- Mỗi dòng chỉ được chứa sản phẩm hoặc gói dịch vụ, không được chứa cả hai.
    -- Số lượng phải lớn hơn 0; dòng gói dịch vụ chỉ được có số lượng bằng 1.
    IF @MaNVLap IS NULL OR @MaCN IS NULL
       OR NOT EXISTS (SELECT 1 FROM @Dong)
       OR @HinhThucThanhToan IS NULL
       OR @HinhThucThanhToan NOT IN (N'Tiền mặt', N'VNPay', N'Thẻ')
       OR EXISTS (
            SELECT 1
            FROM @Dong
            WHERE SoLuong <= 0
               OR (MaSP IS NULL AND MaGoi IS NULL)
               OR (MaSP IS NOT NULL AND MaGoi IS NOT NULL)
               OR (MaGoi IS NOT NULL AND SoLuong <> 1)
       )
        THROW 50017, N'Dữ liệu hóa đơn không hợp lệ.', 1;

    -- Bước 5: Kiểm tra thông tin hội viên khi mua gói dịch vụ.
    -- Nếu chưa có MaHV thì khách hàng phải cung cấp đủ thông tin đăng ký.
    IF EXISTS (SELECT 1 FROM @Dong WHERE MaGoi IS NOT NULL)
       AND @MaHV IS NULL
       AND (
            NULLIF(LTRIM(RTRIM(@HoTenHV)), N'') IS NULL
            OR @GioiTinh IS NULL
            OR @NgaySinh IS NULL
            OR @CCCD IS NULL
            OR @SDTHV IS NULL
       )
        THROW 50017, N'Mua gói bắt buộc có thông tin hội viên.', 1;

    -- Bước 6: Khởi tạo bảng tạm lưu các dòng hóa đơn và đơn giá.
    -- Đơn giá được lấy từ danh mục tại thời điểm lập hóa đơn.
    DECLARE @Gia TABLE
    (
        STT SMALLINT PRIMARY KEY,
        MaSP INT NULL,
        MaGoi INT NULL,
        SoLuong INT NOT NULL,
        DonGia DECIMAL(18,0) NOT NULL
    );

    -- Bước 7: Khởi tạo các biến phục vụ xử lý transaction.
    -- Các biến sẽ được đặt lại trước mỗi lần thử lại khi xảy ra deadlock.
    DECLARE
        @Thu INT = 0,
        @HV INT,
        @TaoMoi BIT,
        @TyLe DECIMAL(4,3),
        @MaSP INT,
        @SL INT,
        @STT SMALLINT,
        @MaGoiDM INT,
        @SoDiem INT,
        @HangMoi INT;

    -- Bước 8: Thực hiện transaction, cho phép thử lại tối đa 3 lần.
    WHILE @Thu < 3
    BEGIN
        BEGIN TRY
            -- Bước 8.1: Đặt lại các biến trước mỗi lần thực hiện.
            -- @HV được khôi phục từ @MaHV vì hội viên mới có thể đã bị rollback.
            SELECT
                @HV = @MaHV,
                @MaHD = NULL,
                @TongTienHang = NULL,
                @GiamGia = NULL,
                @SoTienThanhToan = NULL,
                @MaSP = NULL,
                @STT = NULL,
                @SL = NULL,
                @MaGoiDM = NULL,
                @SoDiem = NULL,
                @HangMoi = NULL,
                @TaoMoi = NULL,
                @TyLe = NULL;

            DELETE FROM @Gia;

            -- Bước 8.2: Bắt đầu transaction.
            -- Các thao tác ghi dữ liệu sau đó sẽ được commit hoặc rollback cùng nhau.
            BEGIN TRANSACTION;

            -- Bước 8.3: Kiểm tra nhân viên và chi nhánh lập hóa đơn.
            -- Nhân viên phải đang làm việc, đúng chức vụ và được phân công
            -- tại chi nhánh vào ngày lập hóa đơn.
            IF NOT EXISTS (
                SELECT 1
                FROM dbo.NhanVien AS nv WITH (HOLDLOCK)
                JOIN dbo.LichSuCongTac AS ls WITH (HOLDLOCK)
                    ON ls.MaNV = nv.MaNV
                JOIN dbo.ChiNhanh AS cn WITH (HOLDLOCK)
                    ON cn.MaCN = ls.MaCN
                WHERE nv.MaNV = @MaNVLap
                  AND nv.TrangThai = N'Đang làm'
                  AND nv.ChucVu IN (N'Nhân viên bán hàng', N'Lễ tân')
                  AND ls.MaCN = @MaCN
                  AND ls.NgayBatDau <= @HomNay
                  AND (
                        ls.NgayKetThuc IS NULL
                        OR ls.NgayKetThuc >= @HomNay
                  )
                  AND cn.TrangThai = N'Đang hoạt động'
            )
                THROW 50018, N'Nhân viên lập hóa đơn không hợp lệ.', 1;

            -- Bước 8.4: Kiểm tra hội viên hiện tại hoặc đăng ký hội viên mới.
            -- UPDLOCK, HOLDLOCK giúp hạn chế thay đổi đồng thời trên hội viên
            -- trong quá trình thanh toán.
            IF @HV IS NOT NULL
            BEGIN
                IF NOT EXISTS (
                    SELECT 1
                    FROM dbo.HoiVien WITH (UPDLOCK, HOLDLOCK)
                    WHERE MaHV = @HV
                )
                    THROW 50017, N'Hội viên không tồn tại.', 1;
            END
            ELSE IF EXISTS (
                SELECT 1 FROM @Dong WHERE MaGoi IS NOT NULL
            )
            BEGIN
                -- Bước 8.4.1: Đăng ký hội viên mới khi khách mua gói.
                -- Thông tin hội viên được tạo trong cùng transaction thanh toán.
                EXEC dbo.usp_DangKy_HV
                    @HoTenHV = @HoTenHV,
                    @GioiTinh = @GioiTinh,
                    @NgaySinh = @NgaySinh,
                    @CCCD = @CCCD,
                    @SDTHV = @SDTHV,
                    @Email = @Email,
                    @NgayDangKy = @HomNay,
                    @MaHV = @HV OUTPUT,
                    @TaoMoi = @TaoMoi OUTPUT,
                    @Now = @Now;
            END;

            -- Bước 8.5: Lấy đơn giá hiện tại của từng sản phẩm hoặc gói dịch vụ.
            -- Giá được lưu vào bảng tạm để không bị thay đổi nếu danh mục
            -- được cập nhật trong những lần giao dịch sau.
            INSERT INTO @Gia (STT, MaSP, MaGoi, SoLuong, DonGia)
            SELECT
                d.STT,
                d.MaSP,
                d.MaGoi,
                d.SoLuong,
                ISNULL(sp.GiaBan, gd.GiaBan)
            FROM @Dong AS d
            LEFT JOIN dbo.SanPham AS sp
                ON sp.MaSP = d.MaSP
            LEFT JOIN dbo.GoiDichVu AS gd
                ON gd.MaGoi = d.MaGoi
            WHERE ISNULL(sp.GiaBan, gd.GiaBan) IS NOT NULL;

            -- Bước 8.6: Kiểm tra tất cả sản phẩm và gói dịch vụ có tồn tại.
            -- Nếu số dòng lấy được không bằng số dòng đầu vào thì hủy giao dịch.
            IF @@ROWCOUNT <> (SELECT COUNT(*) FROM @Dong)
                THROW 50017, N'Sản phẩm hoặc gói dịch vụ không tồn tại.', 1;

            -- Bước 8.7: Lấy tỷ lệ giảm giá của hội viên.
            -- Nếu khách không có hội viên hoặc không có lịch sử hạng thì mặc định 0%.
            SELECT @TyLe = TyLeGiamGia
            FROM dbo.fn_TraHang_TyLeGiam(@HV);

            SET @TyLe = ISNULL(@TyLe, 0);

            -- Bước 8.8: Kiểm tra tỷ lệ giảm giá hợp lệ.
            IF @TyLe < 0 OR @TyLe >= 1
                THROW 50017, N'Tỷ lệ giảm giá không hợp lệ.', 1;

            -- Bước 8.9: Tính tổng tiền hàng, tiền giảm giá và số tiền cần thanh toán.
            SELECT @TongTienHang =
                SUM(CONVERT(DECIMAL(18,0), SoLuong) * DonGia)
            FROM @Gia;

            SET @GiamGia = ROUND(@TongTienHang * @TyLe, 0);
            SET @SoTienThanhToan = @TongTienHang - @GiamGia;

            -- Bước 8.10: Kiểm tra kết quả tính giảm giá.
            IF @GiamGia < 0 OR @GiamGia > @TongTienHang
                THROW 50017, N'Giảm giá hóa đơn không hợp lệ.', 1;

            -- Bước 8.11: Tạo hóa đơn.
            -- Ghi nhận nhân viên, hội viên, chi nhánh, ngày lập,
            -- hình thức thanh toán và số tiền giảm giá.
            INSERT INTO dbo.HoaDon
                (NgayLap, MaNVLap, MaHV, MaCN, GiamGia, HinhThucThanhToan)
            VALUES
                (@HomNay, @MaNVLap, @HV, @MaCN, @GiamGia, @HinhThucThanhToan);

            -- Bước 8.12: Lấy mã hóa đơn vừa được tạo.
            SET @MaHD = CONVERT(INT, SCOPE_IDENTITY());

            -- Bước 8.13: Ghi các dòng chi tiết hóa đơn.
            -- Mỗi dòng lưu đơn giá, số lượng và thời điểm ghi nhận.
            INSERT INTO dbo.ChiTietHoaDon
                (MaHD, STT, DonGia, SoLuong, ThoiGianLap)
            SELECT
                @MaHD, STT, DonGia, SoLuong, @Now
            FROM @Gia;

            -- Bước 8.14: Phân loại các dòng chi tiết thành sản phẩm và gói dịch vụ.
            INSERT INTO dbo.ChiTietHoaDonSP (MaHD, STT, MaSP)
            SELECT @MaHD, STT, MaSP
            FROM @Gia
            WHERE MaSP IS NOT NULL;

            INSERT INTO dbo.ChiTietHoaDonGoi (MaHD, STT, MaGoi)
            SELECT @MaHD, STT, MaGoi
            FROM @Gia
            WHERE MaGoi IS NOT NULL;

            -- Bước 8.15: Trừ tồn kho đối với các dòng sản phẩm.
            -- Xử lý theo MaSP tăng dần để thống nhất thứ tự khóa giữa các giao dịch.
            WHILE 1 = 1
            BEGIN
                SELECT TOP (1)
                    @MaSP = MaSP,
                    @SL = SUM(SoLuong)
                FROM @Gia
                WHERE MaSP IS NOT NULL
                  AND (@MaSP IS NULL OR MaSP > @MaSP)
                GROUP BY MaSP
                ORDER BY MaSP;

                IF @@ROWCOUNT = 0 BREAK;

                -- Chỉ trừ kho khi số lượng tồn đủ đáp ứng số lượng bán.
                UPDATE dbo.TonKho
                SET SoLuongTon = SoLuongTon - @SL
                WHERE MaCN = @MaCN
                  AND MaSP = @MaSP
                  AND SoLuongTon >= @SL;

                -- Không có dòng nào được cập nhật nghĩa là kho không đủ
                -- hoặc sản phẩm chưa được khai báo trong tồn kho chi nhánh.
                IF @@ROWCOUNT = 0
                    THROW 50006, N'Tồn kho không đủ hoặc chưa được khai báo.', 1;
            END;

            -- Bước 8.16: Tạo gói đã mua cho từng dòng gói dịch vụ.
            -- Mỗi gói trong hóa đơn được chuyển cho procedure quản lý hội viên xử lý.
            WHILE 1 = 1
            BEGIN
                SELECT TOP (1) @STT = STT
                FROM @Gia
                WHERE MaGoi IS NOT NULL
                  AND (@STT IS NULL OR STT > @STT)
                ORDER BY STT;

                IF @@ROWCOUNT = 0 BREAK;

                EXEC dbo.usp_Tao_GoiDaMua
                    @MaHD = @MaHD,
                    @STT = @STT,
                    @MaGoiDM = @MaGoiDM OUTPUT;
            END;

            -- Bước 8.17: Ghi điểm tích lũy cho hội viên.
            -- Khách mua lẻ không có hội viên thì bỏ qua bước này.
            IF @HV IS NOT NULL
            BEGIN
                EXEC dbo.usp_Loyalty_GhiDiem
                    @MaHD = @MaHD,
                    @MaHV = @HV,
                    @TongTienHang = @TongTienHang,
                    @NgayLap = @HomNay,
                    @SoDiem = @SoDiem OUTPUT,
                    @HangMoi = @HangMoi OUTPUT,
                    @Now = @Now;
            END;

            -- Bước 8.17b: Ghi nhận doanh thu vào bảng tổng hợp [V3].
            -- Cùng transaction với hóa đơn nên mỗi MaHD được cộng đúng một lần.
            -- Thực hiện cuối giao dịch để giữ khóa dòng tổng hợp ngắn nhất.
            UPDATE dbo.TongHopDoanhThuNgay WITH (UPDLOCK, HOLDLOCK)
            SET TongDoanhThu = TongDoanhThu + @SoTienThanhToan,
                SoHoaDon = SoHoaDon + 1
            WHERE MaCN = @MaCN AND Ngay = @HomNay;

            IF @@ROWCOUNT = 0
                INSERT INTO dbo.TongHopDoanhThuNgay (MaCN, Ngay, TongDoanhThu, SoHoaDon)
                VALUES (@MaCN, @HomNay, @SoTienThanhToan, 1);

            -- Bước 8.18: Hoàn tất transaction.
            -- Chỉ commit khi tất cả thao tác lập hóa đơn, trừ kho,
            -- tạo gói và ghi điểm đều thành công.
            COMMIT TRANSACTION;
            RETURN 0;
        END TRY
        BEGIN CATCH
            -- Bước 9: Rollback transaction nếu có lỗi.
            -- Đảm bảo không để lại dữ liệu dở dang.
            IF XACT_STATE() <> 0
                ROLLBACK TRANSACTION;

            -- Bước 10: Thử lại khi xảy ra deadlock.
            -- Tối đa 3 lần thực hiện, mỗi lần chờ 50 ms trước khi thử lại.
            IF ERROR_NUMBER() = 1205 AND @Thu < 2
            BEGIN
                SET @Thu += 1;
                WAITFOR DELAY '00:00:00.050';
                CONTINUE;
            END;

            -- Bước 11: Nếu lỗi không thể xử lý bằng cách thử lại,
            -- chuyển lỗi về phía chương trình gọi procedure.
            THROW;
        END CATCH;
    END;
END;
GO


/*********************************************************************************
 * Đối tượng: dbo.usp_Them_SanPham
 * Mục đích: Thêm sản phẩm mới vào danh mục sản phẩm.
 * Input:    @TenSP, @LoaiSP, @GiaBan.
 * Output:   @MaSP (mã tự sinh).
 * Bảng:     SanPham.
 * Quy trình:
 *   1. Kiểm tra thông tin đầu vào.
 *   2. Thêm sản phẩm vào danh mục.
 *********************************************************************************/
-- CI-17: Thêm sản phẩm mới
CREATE OR ALTER PROCEDURE dbo.usp_Them_SanPham
    @TenSP NVARCHAR(150),
    @LoaiSP NVARCHAR(30),
    @GiaBan DECIMAL(15,0),
    @MaSP INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Kiểm tra thông tin sản phẩm (MaSP do IDENTITY tự sinh).
    IF NULLIF(LTRIM(RTRIM(@TenSP)), N'') IS NULL
       OR NULLIF(LTRIM(RTRIM(@LoaiSP)), N'') IS NULL
       OR @GiaBan IS NULL OR @GiaBan <= 0
        THROW 50020, N'Thông tin sản phẩm không hợp lệ.', 1;

    -- Bước 2: Thêm sản phẩm và trả mã vừa sinh.
    INSERT INTO dbo.SanPham (TenSP, LoaiSP, GiaBan)
    VALUES (LTRIM(RTRIM(@TenSP)), LTRIM(RTRIM(@LoaiSP)), @GiaBan);

    SET @MaSP = CONVERT(INT, SCOPE_IDENTITY());
END;
GO


/*********************************************************************************
 * Đối tượng: dbo.usp_CapNhat_SanPham
 * Mục đích: Cập nhật tên, loại và giá bán của sản phẩm.
 * Input:    @MaSP, @TenSP, @LoaiSP, @GiaBan.
 * Output:   Không có tham số OUTPUT.
 * Bảng:     SanPham.
 * Quy trình:
 *   1. Kiểm tra thông tin cập nhật.
 *   2. Cập nhật sản phẩm theo mã.
 *   3. Kiểm tra kết quả cập nhật.
 *********************************************************************************/
-- CI-18: Cập nhật thông tin sản phẩm
CREATE OR ALTER PROCEDURE dbo.usp_CapNhat_SanPham
    @MaSP INT,
    @TenSP NVARCHAR(150),
    @LoaiSP NVARCHAR(30),
    @GiaBan DECIMAL(15,0)
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Kiểm tra thông tin cập nhật.
    -- Tên và loại sản phẩm không được để trống; giá bán phải lớn hơn 0.
    IF NULLIF(LTRIM(RTRIM(@TenSP)), N'') IS NULL
       OR NULLIF(LTRIM(RTRIM(@LoaiSP)), N'') IS NULL
       OR @GiaBan IS NULL OR @GiaBan <= 0
        THROW 50020, N'Thông tin sản phẩm không hợp lệ.', 1;

    -- Bước 2: Cập nhật thông tin sản phẩm theo mã sản phẩm.
    UPDATE dbo.SanPham
    SET TenSP = LTRIM(RTRIM(@TenSP)),
        LoaiSP = LTRIM(RTRIM(@LoaiSP)),
        GiaBan = @GiaBan
    WHERE MaSP = @MaSP;

    -- Bước 3: Kiểm tra kết quả cập nhật.
    -- Nếu không có dòng nào được cập nhật thì sản phẩm không tồn tại.
    IF @@ROWCOUNT = 0
        THROW 50022, N'Không tìm thấy sản phẩm.', 1;
END;
GO


/*********************************************************************************
 * Đối tượng: dbo.usp_TraCuu_DanhSachSanPham
 * Mục đích: Tra cứu danh sách sản phẩm, có thể lọc theo loại sản phẩm.
 * Input:    @LoaiSP (NULL để lấy tất cả loại sản phẩm).
 * Output:   Danh sách mã, tên, loại và giá bán sản phẩm.
 * Bảng:     SanPham.
 * Quy trình:
 *   1. Lọc sản phẩm theo loại nếu có điều kiện.
 *   2. Trả về danh sách theo tên sản phẩm.
 *********************************************************************************/
-- CI-19: Tra cứu danh sách sản phẩm
CREATE OR ALTER PROCEDURE dbo.usp_TraCuu_DanhSachSanPham
    @LoaiSP NVARCHAR(30) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Lấy danh sách sản phẩm.
    -- Nếu @LoaiSP là NULL thì không giới hạn loại sản phẩm.
    SELECT MaSP, TenSP, LoaiSP, GiaBan
    FROM dbo.SanPham
    WHERE @LoaiSP IS NULL OR LoaiSP = @LoaiSP
    ORDER BY TenSP, MaSP;
END;
GO


/*********************************************************************************
 * Đối tượng: dbo.usp_TimKiem_SanPham
 * Mục đích: Tìm kiếm sản phẩm theo mã hoặc tên.
 * Input:    @TuKhoa.
 * Output:   Danh sách sản phẩm phù hợp từ khóa.
 * Bảng:     SanPham.
 * Quy trình:
 *   1. Chuẩn hóa và kiểm tra từ khóa.
 *   2. Tìm theo tên hoặc mã sản phẩm.
 *********************************************************************************/
-- CI-20: Tìm kiếm sản phẩm
CREATE OR ALTER PROCEDURE dbo.usp_TimKiem_SanPham
    @TuKhoa NVARCHAR(150)
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Chuẩn hóa từ khóa tìm kiếm.
    -- Loại bỏ khoảng trắng ở đầu và cuối chuỗi.
    SET @TuKhoa = LTRIM(RTRIM(@TuKhoa));

    -- Bước 2: Kiểm tra từ khóa.
    -- Không thực hiện tìm kiếm nếu từ khóa NULL hoặc rỗng.
    IF NULLIF(@TuKhoa, N'') IS NULL
        THROW 50020, N'Từ khóa tìm kiếm không được để trống.', 1;

    -- Bước 3: Tìm kiếm sản phẩm theo tên hoặc mã.
    -- TRY_CONVERT giúp chuyển từ khóa sang INT nếu có thể.
    SELECT MaSP, TenSP, LoaiSP, GiaBan
    FROM dbo.SanPham
    WHERE TenSP LIKE N'%' + @TuKhoa + N'%'
       OR MaSP = TRY_CONVERT(INT, @TuKhoa)
    ORDER BY TenSP, MaSP;
END;
GO


/*********************************************************************************
 * Đối tượng: dbo.usp_TraCuu_GiaBanSanPham
 * Mục đích: Tra cứu giá bán của một sản phẩm.
 * Input:    @MaSP.
 * Output:   Mã, tên, loại và giá bán sản phẩm.
 * Bảng:     SanPham.
 * Quy trình:
 *   1. Kiểm tra sản phẩm có tồn tại.
 *   2. Trả về thông tin giá bán.
 *********************************************************************************/
-- CI-21: Tra cứu giá bán sản phẩm
CREATE OR ALTER PROCEDURE dbo.usp_TraCuu_GiaBanSanPham
    @MaSP INT
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Kiểm tra sản phẩm có tồn tại.
    IF NOT EXISTS (
        SELECT 1 FROM dbo.SanPham WHERE MaSP = @MaSP
    )
        THROW 50022, N'Không tìm thấy sản phẩm.', 1;

    -- Bước 2: Trả về thông tin và giá bán của sản phẩm.
    SELECT MaSP, TenSP, LoaiSP, GiaBan
    FROM dbo.SanPham
    WHERE MaSP = @MaSP;
END;
GO


/*********************************************************************************
 * Đối tượng: dbo.usp_TraCuu_TonKho
 * Mục đích: Tra cứu số lượng tồn kho tại một chi nhánh.
 * Input:    @MaCN, @MaSP (NULL để tra cứu tất cả sản phẩm).
 * Output:   Danh sách sản phẩm và số lượng tồn kho.
 * Bảng:     TonKho, SanPham.
 * Quy trình:
 *   1. Kết hợp thông tin tồn kho với danh mục sản phẩm.
 *   2. Lọc theo chi nhánh và mã sản phẩm nếu có.
 *   3. Trả về kết quả tra cứu.
 *********************************************************************************/
-- CI-23: Tra cứu tồn kho theo chi nhánh
CREATE OR ALTER PROCEDURE dbo.usp_TraCuu_TonKho
    @MaCN INT,
    @MaSP INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Lấy thông tin tồn kho và thông tin sản phẩm tương ứng.
    SELECT
        tk.MaCN,
        tk.MaSP,
        sp.TenSP,
        sp.LoaiSP,
        tk.SoLuongTon,
        sp.GiaBan
    FROM dbo.TonKho AS tk
    JOIN dbo.SanPham AS sp
        ON sp.MaSP = tk.MaSP

    -- Bước 2: Lọc dữ liệu theo chi nhánh và mã sản phẩm.
    -- Nếu @MaSP là NULL thì lấy toàn bộ sản phẩm tại chi nhánh.
    WHERE tk.MaCN = @MaCN
      AND (@MaSP IS NULL OR tk.MaSP = @MaSP)

    -- Bước 3: Sắp xếp kết quả theo tên sản phẩm.
    ORDER BY sp.TenSP, tk.MaSP;
END;
GO


/*********************************************************************************
 * Đối tượng: dbo.usp_KiemTra_TonKho
 * Mục đích: Kiểm tra số lượng tồn kho trước khi bán sản phẩm.
 * Input:    @MaCN, @MaSP, @SoLuongCanBan.
 * Output:   Số lượng tồn, số lượng cần bán và kết quả đủ hàng.
 * Bảng:     TonKho.
 * Quy trình:
 *   1. Kiểm tra số lượng cần bán.
 *   2. Kiểm tra sản phẩm đã được khai báo tồn kho.
 *   3. So sánh số lượng tồn với số lượng cần bán.
 *********************************************************************************/
-- CI-24: Kiểm tra số lượng tồn trước khi bán
CREATE OR ALTER PROCEDURE dbo.usp_KiemTra_TonKho
    @MaCN INT,
    @MaSP INT,
    @SoLuongCanBan INT
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Kiểm tra số lượng cần bán.
    -- Số lượng phải được cung cấp và lớn hơn 0.
    IF @SoLuongCanBan IS NULL OR @SoLuongCanBan <= 0
        THROW 50020, N'Số lượng cần bán phải lớn hơn 0.', 1;

    -- Bước 2: Kiểm tra sản phẩm có tồn tại trong tồn kho chi nhánh.
    IF NOT EXISTS (
        SELECT 1
        FROM dbo.TonKho
        WHERE MaCN = @MaCN AND MaSP = @MaSP
    )
        THROW 50006, N'Không tìm thấy sản phẩm trong tồn kho chi nhánh.', 1;

    -- Bước 3: So sánh số lượng tồn với số lượng cần bán.
    -- DuHang = 1 nếu tồn kho đủ, ngược lại DuHang = 0.
    SELECT
        MaCN,
        MaSP,
        SoLuongTon,
        @SoLuongCanBan AS SoLuongCanBan,
        CASE
            WHEN SoLuongTon >= @SoLuongCanBan THEN 1
            ELSE 0
        END AS DuHang
    FROM dbo.TonKho
    WHERE MaCN = @MaCN AND MaSP = @MaSP;
END;
GO


/*********************************************************************************
 * Đối tượng: dbo.usp_TinhTongTienHoaDon
 * Mục đích: Tính tổng tiền hàng và số tiền thanh toán của hóa đơn.
 * Input:    @MaHD.
 * Output:   Tổng tiền hàng, giảm giá và số tiền thanh toán.
 * Bảng:     HoaDon, ChiTietHoaDon.
 * Quy trình:
 *   1. Kiểm tra hóa đơn có tồn tại.
 *   2. Tính tổng tiền hàng từ các dòng chi tiết.
 *   3. Trừ giảm giá để xác định số tiền thanh toán.
 *********************************************************************************/
-- CI-28: Tính tổng tiền hóa đơn
-- Không lưu tổng tiền vào bảng.
CREATE OR ALTER PROCEDURE dbo.usp_TinhTongTienHoaDon
    @MaHD INT
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Kiểm tra hóa đơn có tồn tại.
    IF NOT EXISTS (
        SELECT 1 FROM dbo.HoaDon WHERE MaHD = @MaHD
    )
        THROW 50022, N'Không tìm thấy hóa đơn.', 1;

    -- Bước 2: Tính tổng tiền hàng từ số lượng và đơn giá từng dòng.
    -- Bước 3: Trừ giảm giá để tính số tiền khách phải thanh toán.
    SELECT
        hd.MaHD,
        SUM(ct.SoLuong * ct.DonGia) AS TongTienHang,
        hd.GiamGia,
        SUM(ct.SoLuong * ct.DonGia) - hd.GiamGia
            AS SoTienThanhToan
    FROM dbo.HoaDon AS hd
    JOIN dbo.ChiTietHoaDon AS ct
        ON ct.MaHD = hd.MaHD
    WHERE hd.MaHD = @MaHD
    GROUP BY hd.MaHD, hd.GiamGia;
END;
GO


/*********************************************************************************
 * Đối tượng: dbo.usp_TraCuu_HoaDon
 * Mục đích: Tra cứu hóa đơn theo mã, chi nhánh, hội viên hoặc khoảng ngày.
 * Input:    @MaHD, @MaCN, @MaHV, @TuNgay, @DenNgay.
 * Output:   Danh sách hóa đơn và thông tin tổng tiền.
 * Bảng:     HoaDon, ChiTietHoaDon.
 * Quy trình:
 *   1. Kiểm tra khoảng thời gian.
 *   2. Lấy thông tin hóa đơn và tổng tiền hàng.
 *   3. Áp dụng các điều kiện lọc.
 *   4. Sắp xếp hóa đơn theo ngày lập.
 *********************************************************************************/
-- CI-30: Tra cứu hóa đơn
CREATE OR ALTER PROCEDURE dbo.usp_TraCuu_HoaDon
    @MaHD INT = NULL,
    @MaCN INT = NULL,
    @MaHV INT = NULL,
    @TuNgay DATE = NULL,
    @DenNgay DATE = NULL,
    @Top INT = 200
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Kiểm tra khoảng ngày tra cứu.
    -- Ngày bắt đầu không được lớn hơn ngày kết thúc.
    IF @TuNgay IS NOT NULL
       AND @DenNgay IS NOT NULL
       AND @TuNgay > @DenNgay
        THROW 50020, N'Khoảng ngày không hợp lệ.', 1;

    -- Bước 2: Lấy thông tin hóa đơn và tính tổng tiền hàng.
    -- OUTER APPLY giúp vẫn hiển thị hóa đơn nếu chưa có dòng chi tiết.
    SELECT TOP (ISNULL(@Top, 200))
        hd.MaHD,
        hd.NgayLap,
        hd.MaNVLap,
        hd.MaHV,
        hd.MaCN,
        hd.GiamGia,
        hd.HinhThucThanhToan,
        ISNULL(t.TongTienHang, 0) AS TongTienHang,
        ISNULL(t.TongTienHang, 0) - hd.GiamGia
            AS SoTienThanhToan
    FROM dbo.HoaDon AS hd
    OUTER APPLY (
        SELECT SUM(ct.SoLuong * ct.DonGia) AS TongTienHang
        FROM dbo.ChiTietHoaDon AS ct
        WHERE ct.MaHD = hd.MaHD
    ) AS t

    -- Bước 3: Lọc hóa đơn theo các điều kiện được truyền vào.
    -- Điều kiện có giá trị NULL sẽ không giới hạn kết quả theo trường đó.
    WHERE (@MaHD IS NULL OR hd.MaHD = @MaHD)
      AND (@MaCN IS NULL OR hd.MaCN = @MaCN)
      AND (@MaHV IS NULL OR hd.MaHV = @MaHV)
      AND (@TuNgay IS NULL OR hd.NgayLap >= @TuNgay)
      AND (
            @DenNgay IS NULL
            OR hd.NgayLap < DATEADD(DAY, 1, @DenNgay)
      )

    -- Bước 4: Sắp xếp hóa đơn mới nhất lên trước.
    ORDER BY hd.NgayLap DESC, hd.MaHD DESC;
END;
GO


/*********************************************************************************
 * Đối tượng: dbo.usp_TraCuu_ChiTietHoaDon
 * Mục đích: Xem các dòng sản phẩm và gói dịch vụ thuộc một hóa đơn.
 * Input:    @MaHD.
 * Output:   Danh sách dòng chi tiết, loại hàng, số lượng, đơn giá và thành tiền.
 * Bảng:     HoaDon, ChiTietHoaDon, ChiTietHoaDonSP, ChiTietHoaDonGoi,
 *           SanPham, GoiDichVu.
 * Quy trình:
 *   1. Kiểm tra hóa đơn có tồn tại.
 *   2. Lấy các dòng chi tiết thuộc sản phẩm.
 *   3. Lấy các dòng chi tiết thuộc gói dịch vụ.
 *   4. Kết hợp và sắp xếp kết quả.
 *********************************************************************************/
-- CI-31: Xem chi tiết hóa đơn
CREATE OR ALTER PROCEDURE dbo.usp_TraCuu_ChiTietHoaDon
    @MaHD INT
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Kiểm tra hóa đơn có tồn tại.
    IF NOT EXISTS (
        SELECT 1 FROM dbo.HoaDon WHERE MaHD = @MaHD
    )
        THROW 50022, N'Không tìm thấy hóa đơn.', 1;

    -- Bước 2: Lấy các dòng chi tiết thuộc sản phẩm.
    -- Kết hợp ChiTietHoaDon với ChiTietHoaDonSP và SanPham.
    SELECT
        ct.MaHD,
        ct.STT,
        N'Sản phẩm' AS LoaiDong,
        sp.MaSP AS MaHang,
        sp.TenSP AS TenHang,
        ct.SoLuong,
        ct.DonGia,
        ct.SoLuong * ct.DonGia AS ThanhTien,
        ct.ThoiGianLap
    FROM dbo.ChiTietHoaDon AS ct
    JOIN dbo.ChiTietHoaDonSP AS ctsp
        ON ctsp.MaHD = ct.MaHD
       AND ctsp.STT = ct.STT
    JOIN dbo.SanPham AS sp
        ON sp.MaSP = ctsp.MaSP
    WHERE ct.MaHD = @MaHD

    UNION ALL

    -- Bước 3: Lấy các dòng chi tiết thuộc gói dịch vụ.
    -- Kết hợp ChiTietHoaDon với ChiTietHoaDonGoi và GoiDichVu.
    SELECT
        ct.MaHD,
        ct.STT,
        N'Gói dịch vụ' AS LoaiDong,
        gd.MaGoi AS MaHang,
        gd.TenGoi AS TenHang,
        ct.SoLuong,
        ct.DonGia,
        ct.SoLuong * ct.DonGia AS ThanhTien,
        ct.ThoiGianLap
    FROM dbo.ChiTietHoaDon AS ct
    JOIN dbo.ChiTietHoaDonGoi AS ctg
        ON ctg.MaHD = ct.MaHD
       AND ctg.STT = ct.STT
    JOIN dbo.GoiDichVu AS gd
        ON gd.MaGoi = ctg.MaGoi
    WHERE ct.MaHD = @MaHD

    -- Bước 4: Kết hợp hai loại dòng và sắp xếp theo số thứ tự chi tiết.
    ORDER BY STT;
END;
GO


/*********************************************************************************
 * Đối tượng: dbo.usp_BaoCao_DoanhThu
 * Mục đích: Tổng hợp doanh thu theo ngày, tháng, quý hoặc năm.
 * Input:    @TuNgay, @DenNgay, @CapDo, @MaCN.
 * Output:   Doanh thu và số hóa đơn theo kỳ báo cáo, chi nhánh.
 * Bảng:     HoaDon, ChiTietHoaDon.
 * Quy trình:
 *   1. Kiểm tra khoảng thời gian và cấp độ báo cáo.
 *   2. Tính doanh thu của từng hóa đơn.
 *   3. Gom hóa đơn theo kỳ báo cáo.
 *   4. Tổng hợp doanh thu và số hóa đơn.
 *********************************************************************************/
-- CI-32: Báo cáo doanh thu theo ngày/tháng/quý/năm
CREATE OR ALTER PROCEDURE dbo.usp_BaoCao_DoanhThu
    @TuNgay DATE,
    @DenNgay DATE,
    @CapDo NVARCHAR(10) = N'THANG',
    @MaCN INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Kiểm tra khoảng thời gian báo cáo.
    IF @TuNgay IS NULL OR @DenNgay IS NULL
       OR @TuNgay > @DenNgay
        THROW 50020, N'Khoảng thời gian không hợp lệ.', 1;

    -- Bước 2: Kiểm tra cấp độ báo cáo.
    -- Chỉ chấp nhận NGAY, THANG, QUY hoặc NAM.
    IF @CapDo IS NULL OR @CapDo NOT IN (N'NGAY', N'THANG', N'QUY', N'NAM')
        THROW 50020, N'Cấp độ báo cáo không hợp lệ.', 1;

    -- Bước 3: Đọc từ bảng tổng hợp ngày [V3], gom theo cấp độ được chọn.
    SELECT
        t.MaCN,
        @CapDo AS CapDoBaoCao,
        k.KyBaoCao,
        SUM(t.SoHoaDon) AS SoHoaDon,
        SUM(t.TongDoanhThu) AS TongDoanhThu
    FROM dbo.TongHopDoanhThuNgay AS t
    CROSS APPLY (
        SELECT CASE @CapDo
            WHEN N'NGAY'  THEN t.Ngay
            WHEN N'THANG' THEN DATEFROMPARTS(YEAR(t.Ngay), MONTH(t.Ngay), 1)
            WHEN N'QUY'   THEN DATEFROMPARTS(YEAR(t.Ngay), (DATEPART(QUARTER, t.Ngay) - 1) * 3 + 1, 1)
            ELSE DATEFROMPARTS(YEAR(t.Ngay), 1, 1)
        END AS KyBaoCao
    ) AS k
    WHERE t.Ngay >= @TuNgay
      AND t.Ngay <= @DenNgay
      AND (@MaCN IS NULL OR t.MaCN = @MaCN)
    GROUP BY t.MaCN, k.KyBaoCao
    ORDER BY TongDoanhThu DESC, k.KyBaoCao DESC, t.MaCN;
END;
GO


/*********************************************************************************
 * Đối tượng: dbo.usp_ThongKe_SanPhamBanChay
 * Mục đích: Thống kê sản phẩm bán chạy theo từng chi nhánh.
 * Input:    @TuNgay, @DenNgay, @MaCN, @TopN.
 * Output:   Danh sách sản phẩm, số lượng bán, doanh thu và thứ hạng.
 * Bảng:     HoaDon, ChiTietHoaDon, ChiTietHoaDonSP, SanPham.
 * Quy trình:
 *   1. Kiểm tra khoảng thời gian và số lượng TopN.
 *   2. Tổng hợp số lượng bán và doanh thu từng sản phẩm.
 *   3. Xếp hạng sản phẩm trong từng chi nhánh.
 *   4. Trả về các sản phẩm thuộc TopN.
 *********************************************************************************/
-- CI-33: Thống kê sản phẩm bán chạy nhất theo chi nhánh
CREATE OR ALTER PROCEDURE dbo.usp_ThongKe_SanPhamBanChay
    @TuNgay DATE,
    @DenNgay DATE,
    @MaCN INT = NULL,
    @TopN INT = 10
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Kiểm tra khoảng thời gian thống kê.
    IF @TuNgay IS NULL OR @DenNgay IS NULL
       OR @TuNgay > @DenNgay
        THROW 50020, N'Khoảng thời gian không hợp lệ.', 1;

    -- Bước 2: Kiểm tra số lượng sản phẩm cần lấy trong TopN.
    IF @TopN IS NULL OR @TopN <= 0 OR @TopN > 100
        THROW 50020, N'TopN phải từ 1 đến 100.', 1;

    -- Bước 3: Tổng hợp số lượng bán và doanh thu của từng sản phẩm.
    -- Chỉ thống kê các dòng hóa đơn thuộc sản phẩm, không tính gói dịch vụ.
    ;WITH ThongKe AS
    (
        SELECT
            hd.MaCN,
            sp.MaSP,
            sp.TenSP,
            sp.LoaiSP,
            SUM(ct.SoLuong) AS TongSoLuongBan,
            SUM(ct.SoLuong * ct.DonGia) AS DoanhThu
        FROM dbo.HoaDon AS hd
        JOIN dbo.ChiTietHoaDon AS ct
            ON ct.MaHD = hd.MaHD
        JOIN dbo.ChiTietHoaDonSP AS ctsp
            ON ctsp.MaHD = ct.MaHD
           AND ctsp.STT = ct.STT
        JOIN dbo.SanPham AS sp
            ON sp.MaSP = ctsp.MaSP
        WHERE hd.NgayLap >= @TuNgay
          AND hd.NgayLap < DATEADD(DAY, 1, @DenNgay)
          AND (@MaCN IS NULL OR hd.MaCN = @MaCN)
        GROUP BY
            hd.MaCN,
            sp.MaSP,
            sp.TenSP,
            sp.LoaiSP
    ),

    -- Bước 4: Xếp hạng sản phẩm trong từng chi nhánh.
    -- Sản phẩm có số lượng bán cao hơn được xếp hạng cao hơn.
    XepHang AS
    (
        SELECT *,
            ROW_NUMBER() OVER (
                PARTITION BY MaCN
                ORDER BY TongSoLuongBan DESC, MaSP
            ) AS HangBanChay
        FROM ThongKe
    )

    -- Bước 5: Trả về danh sách sản phẩm thuộc TopN của từng chi nhánh.
    SELECT
        MaCN,
        MaSP,
        TenSP,
        LoaiSP,
        TongSoLuongBan,
        DoanhThu,
        HangBanChay
    FROM XepHang
    WHERE HangBanChay <= @TopN
    ORDER BY MaCN, HangBanChay;
END;
GO


/*********************************************************************************
 * Đối tượng: dbo.usp_BaoCao_TonKho
 * Mục đích: Tổng hợp số lượng và giá trị tồn kho theo chi nhánh, loại sản phẩm.
 * Input:    @MaCN, @LoaiSP, @ChiHienConTon.
 * Output:   Danh sách sản phẩm, số lượng tồn và giá trị tồn kho.
 * Bảng:     TonKho, SanPham.
 * Quy trình:
 *   1. Kết hợp thông tin tồn kho và danh mục sản phẩm.
 *   2. Lọc theo chi nhánh, loại sản phẩm và tình trạng tồn kho.
 *   3. Tính giá trị tồn kho và trả về kết quả.
 *********************************************************************************/
-- CI-34: Báo cáo tồn kho thực phẩm bổ sung/phụ kiện
CREATE OR ALTER PROCEDURE dbo.usp_BaoCao_TonKho
    @MaCN INT = NULL,
    @LoaiSP NVARCHAR(30) = NULL,
    @ChiHienConTon BIT = 0
AS
BEGIN
    SET NOCOUNT ON;

    -- Bước 1: Kết hợp thông tin tồn kho với danh mục sản phẩm.
    SELECT
        tk.MaCN,
        tk.MaSP,
        sp.TenSP,
        sp.LoaiSP,
        tk.SoLuongTon,
        sp.GiaBan,

        -- Bước 2: Tính giá trị tồn kho dựa trên số lượng tồn và giá bán.
        tk.SoLuongTon * sp.GiaBan AS GiaTriTonKho
    FROM dbo.TonKho AS tk
    JOIN dbo.SanPham AS sp
        ON sp.MaSP = tk.MaSP

    -- Bước 3: Lọc theo chi nhánh, loại sản phẩm và tình trạng tồn kho.
    -- Nếu @ChiHienConTon = 1 thì chỉ hiển thị sản phẩm còn hàng.
    WHERE (@MaCN IS NULL OR tk.MaCN = @MaCN)
      AND (@LoaiSP IS NULL OR sp.LoaiSP = @LoaiSP)
      AND (
            ISNULL(@ChiHienConTon, 0) = 0
            OR tk.SoLuongTon > 0
      )

    -- Bước 4: Sắp xếp kết quả theo chi nhánh, loại và tên sản phẩm.
    ORDER BY tk.MaCN, sp.LoaiSP, sp.TenSP;
END;
GO


/*********************************************************************************
 * Đối tượng: dbo.usp_BaoCao_TyLeLapDay
 * Mục đích: Tỷ lệ lấp đầy theo chi nhánh và khung giờ (DM-15).
 * Cách tính: (số lượt check-in trong khung giờ / số ngày của kỳ) / SucChua * 100.
 *            Đây là tỷ lệ LƯỢT VÀO, không phải số người có mặt đồng thời.
 *********************************************************************************/
CREATE OR ALTER FUNCTION dbo.fn_LapDayTheoGio (@TuNgay DATE, @DenNgay DATE)
RETURNS TABLE
AS
RETURN
    -- Số hội viên CÓ MẶT trong từng giờ (KB-10). Lượt chưa check-out:
    -- hôm nay tính đến hiện tại, ngày cũ chỉ tính giờ vào.
    SELECT ci.MaCN,
           CAST(s.Moc AS DATE) AS Ngay,
           CAST(DATEPART(HOUR, s.Moc) AS TINYINT) AS Gio,
           COUNT(DISTINCT ci.MaHV) AS SoHoiVien
    FROM dbo.CheckIn AS ci
    CROSS APPLY (VALUES (
        DATEADD(HOUR, DATEDIFF(HOUR, '19000101', ci.ThoiGianVao), CAST('19000101' AS DATETIME2(3))),
        ISNULL(ci.ThoiGianRa,
               CASE WHEN CAST(ci.ThoiGianVao AS DATE) = CAST(SYSDATETIME() AS DATE)
                    THEN CAST(SYSDATETIME() AS DATETIME2(3)) ELSE ci.ThoiGianVao END)
    )) AS v(GioVao, GioRa)
    CROSS APPLY (VALUES (0),(1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),
                        (12),(13),(14),(15),(16),(17),(18),(19),(20),(21),(22),(23)) AS n(n)
    CROSS APPLY (VALUES (DATEADD(HOUR, n.n, v.GioVao))) AS s(Moc)
    -- Lùi 1 ngày để không bỏ sót lượt kéo qua nửa đêm.
    WHERE ci.ThoiGianVao >= DATEADD(DAY, -1, CAST(@TuNgay AS DATETIME2(3)))
      AND ci.ThoiGianVao <  DATEADD(DAY, 1, CAST(@DenNgay AS DATETIME2(3)))
      AND (n.n = 0 OR s.Moc < v.GioRa)
      AND s.Moc >= CAST(@TuNgay AS DATETIME2(3))
      AND s.Moc <  DATEADD(DAY, 1, CAST(@DenNgay AS DATETIME2(3)))
    GROUP BY ci.MaCN, CAST(s.Moc AS DATE), CAST(DATEPART(HOUR, s.Moc) AS TINYINT);
GO

CREATE OR ALTER PROCEDURE dbo.usp_BaoCao_TyLeLapDay
    @TuNgay DATE,
    @DenNgay DATE,
    @MaCN INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF @TuNgay IS NULL OR @DenNgay IS NULL OR @TuNgay > @DenNgay
        THROW 50020, N'Khoảng thời gian không hợp lệ.', 1;

    DECLARE @SoNgay INT = DATEDIFF(DAY, @TuNgay, @DenNgay) + 1;
    DECLARE @HomNay DATE = CAST(SYSDATETIME() AS DATE);

    -- Ngày đã tổng hợp đọc từ TongHopLapDayGio; phần chưa tổng hợp (gồm hôm nay)
    -- tính trực tiếp từ CheckIn.
    DECLARE @TuTrucTiep DATE =
        ISNULL(DATEADD(DAY, 1, (SELECT MAX(Ngay) FROM dbo.TongHopLapDayGio)), @TuNgay);
    IF @TuTrucTiep > @HomNay SET @TuTrucTiep = @HomNay;
    IF @TuTrucTiep < @TuNgay SET @TuTrucTiep = @TuNgay;

    ;WITH DuLieu AS
    (
        SELECT MaCN, Gio, SoHoiVien
        FROM dbo.TongHopLapDayGio
        WHERE Ngay >= @TuNgay AND Ngay <= @DenNgay AND Ngay < @TuTrucTiep
        UNION ALL
        SELECT MaCN, Gio, SoHoiVien
        FROM dbo.fn_LapDayTheoGio(@TuTrucTiep, @DenNgay)
        WHERE @TuTrucTiep <= @DenNgay
    )
    SELECT
        d.MaCN,
        cn.TenCN,
        d.Gio AS KhungGio,
        SUM(d.SoHoiVien) AS SoHoiVienCoMat,
        CAST(SUM(d.SoHoiVien) * 100.0 / @SoNgay / cn.SucChua AS DECIMAL(9,2)) AS TyLeLapDay
    FROM DuLieu AS d
    JOIN dbo.ChiNhanh AS cn ON cn.MaCN = d.MaCN
    WHERE @MaCN IS NULL OR d.MaCN = @MaCN
    GROUP BY d.MaCN, cn.TenCN, cn.SucChua, d.Gio
    ORDER BY d.MaCN, d.Gio
    OPTION (RECOMPILE);
END;
GO

-- [V3] Nạp lại tổng hợp doanh thu từ dữ liệu gốc (sau seed hoặc khi đối soát thấy lệch).
CREATE OR ALTER PROCEDURE dbo.usp_TongHop_DoanhThu
    @TuNgay DATE = NULL,
    @DenNgay DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SELECT @TuNgay = ISNULL(@TuNgay, '19000101'), @DenNgay = ISNULL(@DenNgay, '99991231');

    BEGIN TRANSACTION;

    DELETE FROM dbo.TongHopDoanhThuNgay WITH (TABLOCKX)
    WHERE Ngay >= @TuNgay AND Ngay <= @DenNgay;

    INSERT INTO dbo.TongHopDoanhThuNgay (MaCN, Ngay, TongDoanhThu, SoHoaDon)
    SELECT h.MaCN, h.NgayLap, SUM(h.DoanhThu), COUNT(*)
    FROM (
        SELECT hd.MaHD, hd.MaCN, hd.NgayLap,
               SUM(ct.SoLuong * ct.DonGia) - hd.GiamGia AS DoanhThu
        FROM dbo.HoaDon AS hd
        JOIN dbo.ChiTietHoaDon AS ct ON ct.MaHD = hd.MaHD
        WHERE hd.NgayLap >= @TuNgay AND hd.NgayLap <= @DenNgay
        GROUP BY hd.MaHD, hd.MaCN, hd.NgayLap, hd.GiamGia
    ) AS h
    GROUP BY h.MaCN, h.NgayLap;

    COMMIT TRANSACTION;
END;
GO

-- [V3] Tổng hợp lượt có mặt theo giờ cho các ngày đã kết thúc.
-- Không truyền tham số: nạp tiếp từ ngày cuối đã có (làm lại 1 ngày) đến hôm qua.
CREATE OR ALTER PROCEDURE dbo.usp_Job_TongHopLapDay
    @TuNgay DATE = NULL,
    @DenNgay DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @HomQua DATE = DATEADD(DAY, -1, CAST(SYSDATETIME() AS DATE));
    SET @DenNgay = CASE WHEN @DenNgay IS NULL OR @DenNgay > @HomQua THEN @HomQua ELSE @DenNgay END;
    SET @TuNgay = COALESCE(@TuNgay,
                           (SELECT MAX(Ngay) FROM dbo.TongHopLapDayGio),
                           (SELECT CAST(MIN(ThoiGianVao) AS DATE) FROM dbo.CheckIn));
    IF @TuNgay IS NULL OR @TuNgay > @DenNgay RETURN;

    BEGIN TRANSACTION;

    DELETE FROM dbo.TongHopLapDayGio
    WHERE Ngay >= @TuNgay AND Ngay <= @DenNgay;

    INSERT INTO dbo.TongHopLapDayGio (MaCN, Ngay, Gio, SoHoiVien)
    SELECT MaCN, Ngay, Gio, SoHoiVien
    FROM dbo.fn_LapDayTheoGio(@TuNgay, @DenNgay);

    COMMIT TRANSACTION;
END;
GO

-- [V3] Đối soát: trả về các (chi nhánh, ngày) mà tổng hợp lệch dữ liệu gốc.
CREATE OR ALTER PROCEDURE dbo.usp_DoiSoat_DoanhThu
    @TuNgay DATE,
    @DenNgay DATE
AS
BEGIN
    SET NOCOUNT ON;

    ;WITH Goc AS
    (
        SELECT h.MaCN, h.NgayLap AS Ngay, SUM(h.DoanhThu) AS DoanhThu, COUNT(*) AS SoHoaDon
        FROM (
            SELECT hd.MaHD, hd.MaCN, hd.NgayLap,
                   SUM(ct.SoLuong * ct.DonGia) - hd.GiamGia AS DoanhThu
            FROM dbo.HoaDon AS hd
            JOIN dbo.ChiTietHoaDon AS ct ON ct.MaHD = hd.MaHD
            WHERE hd.NgayLap >= @TuNgay AND hd.NgayLap <= @DenNgay
            GROUP BY hd.MaHD, hd.MaCN, hd.NgayLap, hd.GiamGia
        ) AS h
        GROUP BY h.MaCN, h.NgayLap
    ),
    TongHop AS
    (
        SELECT MaCN, Ngay, TongDoanhThu, SoHoaDon
        FROM dbo.TongHopDoanhThuNgay
        WHERE Ngay >= @TuNgay AND Ngay <= @DenNgay
    )
    SELECT ISNULL(g.MaCN, t.MaCN) AS MaCN, ISNULL(g.Ngay, t.Ngay) AS Ngay,
           g.DoanhThu AS DoanhThuGoc, t.TongDoanhThu AS DoanhThuTongHop,
           g.SoHoaDon AS SoHoaDonGoc, t.SoHoaDon AS SoHoaDonTongHop
    FROM Goc AS g
    FULL JOIN TongHop AS t ON t.MaCN = g.MaCN AND t.Ngay = g.Ngay
    WHERE g.MaCN IS NULL OR t.MaCN IS NULL
       OR g.DoanhThu <> t.TongDoanhThu OR g.SoHoaDon <> t.SoHoaDon;
END;
GO
