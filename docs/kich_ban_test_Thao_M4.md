# Kịch bản test Web App — Thảo (M4: Hóa đơn & Báo cáo)

Ngày lập: 27/12/2026  
Người thực hiện: Thảo (chủ trì) · Người kiểm chứng chéo: Tony  
Phạm vi đối chiếu báo cáo: **KB-02, KB-10** · **KT-03** (theo phân công GĐ2, gồm minh chứng hóa đơn, doanh thu, tỷ lệ lấp đầy) · **DM-02, DM-14, DM-15** (Chương 1, 4, 5 — `docs/Báo cáo GĐ 2.md`).

Mục tiêu: test trực tiếp trên web app rằng module Hóa đơn & Báo cáo hoạt động đúng mô tả trong báo cáo, gọi đúng thủ tục/hàm/bảng đã cài, xử lý đúng ca lỗi/rollback, số liệu báo cáo khớp dữ liệu gốc và khớp chéo với module M3 của Tony.

---

## 0. Đối chiếu báo cáo ↔ web app ↔ SQL

| Mã | KB / KT trong báo cáo | Màn hình web | API | Thủ tục / hàm / bảng SQL thực tế | File nguồn |
| --- | --- | --- | --- | --- | --- |
| DM-02 | KB-02 · KT-03 phần lập hóa đơn | **Hóa đơn & Báo cáo → Lập hóa đơn** | `POST /api/m4/lap-hoa-don` | `dbo.usp_ThanhToan_HoaDon` + TVP `dbo.tvp_DongHoaDon`; gọi con `usp_DangKy_HV`, `usp_Tao_GoiDaMua`, `usp_Loyalty_GhiDiem`; bảng `HoaDon`, `ChiTietHoaDon`, `ChiTietHoaDonSP`, `ChiTietHoaDonGoi`, `TonKho`, `GoiDaMua`, `LichSuDiem`, `LichSuHang`, `TongHopDoanhThuNgay` | `app/routes/module4.js`, `app/public/js/module4.js`, `scripts/02_programmability/20_procs_sales.sql`, `scripts/02_programmability/10_procs_membership.sql` |
| DM-14 | KB-10 · KT-03 (phân công GĐ2; Chương 4 gọi báo cáo doanh thu là KT-02) | **Hóa đơn & Báo cáo → Báo cáo doanh thu** | `GET /api/m4/bao-cao-doanh-thu` | `dbo.usp_BaoCao_DoanhThu`, đọc bảng tổng hợp `dbo.TongHopDoanhThuNgay`; nút **Đối soát dữ liệu** gọi `dbo.usp_DoiSoat_DoanhThu` | `app/routes/module4.js`, `app/public/js/module4.js`, `scripts/02_programmability/20_procs_sales.sql` |
| DM-15 | KB-10 · KT-03 | **Hóa đơn & Báo cáo → Tỷ lệ lấp đầy** (tiêu đề form: *Báo cáo mức sử dụng phòng*) | `GET /api/m4/bao-cao-ty-le-lap-day` | `dbo.usp_BaoCao_TyLeLapDay`, `dbo.fn_LapDayTheoGio`, bảng tổng hợp `dbo.TongHopLapDayGio`, sức chứa `dbo.ChiNhanh.SucChua` | như trên |
| KIỂM CHỨNG | KT-03 | Mục 5 bên dưới | — | `scripts/04_tests/20_test_sales.sql` (PASS 14 / FAIL 0) | script test SQL |

**Điểm cần biết trước khi test:**

- `docs/Báo cáo GĐ 2.md` mục 5.3 còn nhãn **[outdate]** và ghi tên cũ: `sp_LapHoaDon`, `sp_BaoCaoDoanhThu`, `sp_BaoCaoTyLeLapDay`. Đối tượng **thực tế đã cài** là `dbo.usp_ThanhToan_HoaDon` (nhận TVP `dbo.tvp_DongHoaDon`), `dbo.usp_BaoCao_DoanhThu`, `dbo.usp_BaoCao_TyLeLapDay` (dùng `dbo.fn_LapDayTheoGio`), thêm `dbo.usp_DoiSoat_DoanhThu` để đối soát. Khi test, đối chiếu các tên thực tế này; không tìm/gọi tên cũ.
- Trong báo cáo mục 4.2: KT-02 là báo cáo doanh thu, KT-03 là báo cáo tỷ lệ lấp đầy. Theo `docs/Phan_cong_GĐ2.md`, Thảo chủ trì **KT-03** với phạm vi KB-02 + KB-10 (gồm cả hóa đơn, doanh thu, lấp đầy); Tony hỗ trợ ở KB-10/KT-03.
- **Báo cáo mô tả (tóm tắt để đối chiếu):**
  - **KB-02:** thu ngân chọn sản phẩm hoặc gói; kiểm tra nhân viên, chi nhánh đang mở, đủ tồn kho, chi nhánh có tiện ích phù hợp với gói; lấy giá hiện hành; hội viên được giảm theo hạng hiện tại; sau thanh toán thành công, trong **một giao dịch duy nhất**: ghi hóa đơn + dòng, trừ tồn sản phẩm, tạo quyền sử dụng cho từng gói, cộng điểm; lỗi ở bước nào thì hủy toàn bộ, không ghi gì.
  - **KB-03 (liên quan khi DM-02 cộng điểm):** điểm = phần nguyên của (tổng tiền hàng / 100.000); đủ ngưỡng thì ghi thêm dòng nâng hạng; hạng mới chỉ giảm giá từ hóa đơn kế tiếp.
  - **KB-10:** doanh thu = tổng thành tiền các dòng hóa đơn trừ giảm giá (mỗi hóa đơn trừ giảm giá một lần); tỷ lệ lấp đầy của một giờ = số hội viên có mặt trong giờ đó / sức chứa chi nhánh; đọc từ bảng tổng hợp thay vì quét log lớn.

---

## 1. Chuẩn bị môi trường

### 1.1. Khởi động và kiểm tra API

```bash
cd app
npm start          # hoặc node server.js; sửa backend phải restart server, sửa file tĩnh chỉ cần Ctrl+F5
```

- Web: `http://localhost:3000`
- Kiểm tra API sống:

```bash
curl -s http://localhost:3000/api/m4/_info
```

Kỳ vọng: `ok=true`, `module=M4`, có các endpoint DM-02, DM-14, DM-15, đối soát; danh sách `implementedObjects` có `usp_ThanhToan_HoaDon`, `usp_BaoCao_DoanhThu`, `usp_BaoCao_TyLeLapDay`, `fn_LapDayTheoGio`, `usp_DoiSoat_DoanhThu`.

- Lệnh SQL dùng cho mọi phần kiểm tra DB:

```bash
docker exec -i fitlife-mssql2022 /opt/mssql-tools18/bin/sqlcmd \
  -S localhost -U sa -P 'Demo@2026' -C -d FitLifeHub -W -s '|' -Q "<câu lệnh SQL>"
```

> Test UI/API sẽ **ghi dữ liệu thật** (hóa đơn, tồn kho, hội viên/gói mới, doanh thu). Không xóa dữ liệu giữa chừng; nếu chạy lại kịch bản, dùng CCCD/SĐT khác và chụp lại baseline. Script `20_test_sales.sql` tự mở transaction và ROLLBACK từng ca, không để lại dữ liệu bán hàng.

### 1.2. Chụp baseline trước khi test UI/API

Chạy và ghi lại kết quả vào log test. Ngày tham chiếu dưới đây là **27/12/2026**; nếu test ngày khác, thay ngày bằng `CAST(SYSDATETIME() AS DATE)`.

```sql
SET NOCOUNT ON;
SELECT SYSDATETIME() AS ThoiDiemChup, CAST(SYSDATETIME() AS DATE) AS HomNay;

-- Hóa đơn toàn hệ thống + hôm nay tại CN1
SELECT COUNT(*) AS SoHD, MAX(MaHD) AS MaxHD FROM dbo.HoaDon;
SELECT COUNT(*) AS SoHD_CN1_HomNay
FROM dbo.HoaDon
WHERE MaCN = 1 AND NgayLap = CAST(SYSDATETIME() AS DATE);
SELECT Ngay, MaCN, SoHoaDon, TongDoanhThu
FROM dbo.TongHopDoanhThuNgay
WHERE MaCN = 1 AND Ngay = CAST(SYSDATETIME() AS DATE);

-- Tồn kho sản phẩm 1 và 7 tại CN1
SELECT MaSP, SoLuongTon FROM dbo.TonKho WHERE MaCN = 1 AND MaSP IN (1, 7);

-- Hội viên mẫu: hạng + tỷ lệ giảm
SELECT hv.MaHV, hv.HoTenHV, hv.DiemTichLuy, ht.TenHang, ht.TyLeGiamGia
FROM dbo.HoiVien hv
CROSS APPLY (SELECT TOP (1) MaHang FROM dbo.LichSuHang l
             WHERE l.MaHV = hv.MaHV ORDER BY ThoiDiemHieuLuc DESC) x
JOIN dbo.HangThanhVien ht ON ht.MaHang = x.MaHang
WHERE hv.MaHV IN (140, 160, 180);
SELECT * FROM dbo.fn_TraHang_TyLeGiam(160);

-- Hội viên mới: max MaHV + kiểm tra CCCD/SĐT định dùng chưa tồn tại
SELECT COUNT(*) AS SoHV, MAX(MaHV) AS MaxHV FROM dbo.HoiVien;
SELECT MaHV, HoTenHV, CCCD, SDTHV
FROM dbo.HoiVien
WHERE CCCD = '999000000001' OR SDTHV = '0999000001';

-- Lấp đầy hôm nay tại CN1 (phần chưa tổng hợp, tính trực tiếp từ CheckIn)
SELECT MaCN, Gio, SoHoiVien
FROM dbo.fn_LapDayTheoGio(CAST(SYSDATETIME() AS DATE), CAST(SYSDATETIME() AS DATE))
WHERE MaCN = 1
ORDER BY Gio;
```

**Giá trị tham chiếu lúc lập kịch bản (27/12/2026 ~22:20):**

| Hạng mục | Giá trị |
| --- | --- |
| Ngày hiện tại của DB | `2026-12-27` |
| Chi nhánh | 12 chi nhánh đang hoạt động; CN1 `SucChua=200`, giờ mở `06:00–22:00`; có 12 gói dịch vụ, 100 sản phẩm |
| Nhân viên bán hàng/lễ tân CN1 | `61`, `73` (Lễ tân); `85`, `97` (Nhân viên bán hàng) — dùng `85` |
| Sản phẩm 1 | `San pham 001`, giá `470.000`, tồn CN1 `26` |
| Sản phẩm 7 | `San pham 007`, giá `2.690.000`, tồn CN1 `23` |
| Gói 1 | `Gym 3 tháng`, thời hạn 3 tháng, giá `1.500.000` |
| Hóa đơn toàn hệ thống | `90010` hóa đơn, max `MaHD=90011` |
| Doanh thu CN1 hôm nay 27/12 (trong `TongHopDoanhThuNgay`) | `21` hóa đơn / `79.365.000` (đã gồm 2 HĐ test trước `#90009`, `#90011`) |
| HV `160` | Nguyễn Hải Bình, Gold 5%, `481` điểm |
| HV `180` | Nguyễn Hùng Bình, Gold 5%, `466` điểm |
| HV `140` | Nguyễn Anh Bình, Platinum 10%, `511` điểm (đã bị đổi hạng do test trước — **không dùng làm mẫu Gold**) |
| Hội viên | max `MaHV=40052`; CCCD/SĐT `999000000001` / `0999000001` chưa tồn tại (mẫu đã dùng trước đó: `999999999901` / `0999999901`, HV 40051) |
| DM-14 tháng 06/2026 CN1 | 1 dòng kỳ `2026-06-01`, cấp `THANG`: `343` HĐ / `1.146.350.000` |
| DM-15 tháng 06/2026 CN1 | `24` dòng; cao nhất khung giờ `2` (`02:00–03:00`): `324` lượt / `5,40%` |
| DM-15 CN1 hôm nay 27/12 | tham chiếu giờ 20 = `60`, 21 = `63`, 22 = `67` (cao nhất `67` / `33,5%`) |
| Đối soát doanh thu | kỳ `2026-06-01..2026-06-30` và `2026-12-27..2026-12-27`: `0` dòng lệch |

> Luôn dùng **baseline chụp ngay trước khi test** để tính delta; các số trên chỉ để đối chiếu nhanh. Nếu test ngày khác, mọi kỳ vọng ngày/doanh thu phải đổi theo ngày thực tế.

### 1.3. Dữ liệu mẫu và lưu ý tác động

- **Khách lẻ:** không nhập Mã hội viên, CN1, NV `85`, `Tiền mặt`, SP1 số lượng 1.
- **Khách mới mua gói:** CN1, NV `85`, `VNPay`, gói 1; thông tin khách mới:
  - Họ tên: `Khách Test Thảo`
  - Giới tính: `Nữ`; Ngày sinh: `1998-05-20`
  - CCCD: `999000000001`; SĐT: `0999000001`; Email: `thao.test@example.com`
  - Nếu CCCD/SĐT đã tồn tại (chạy lại lần 2), tăng đuôi số (ví dụ `999000000002` / `0999000002`); trùng CCCD/SĐT của người khác sẽ lỗi `50014`.
- **Hội viên Gold mẫu:** HV `180` (hỗn hợp) và HV `160` (bán lẻ); nếu dữ liệu đã bị thay đổi, chọn một hội viên Gold khác bằng truy vấn baseline và tính lại kỳ vọng (Gold luôn giảm 5%).
- **Dữ liệu M2/M3 liên quan:** hội viên mới tạo ở M4-03 xuất hiện bên M2 và được check-in ở M3 (xem mục 5). Không xóa hội viên/gói/hóa đơn giữa buổi test.
- Nên chạy `scripts/04_tests/20_test_sales.sql` **trước khi chụp baseline UI** (script tự rollback nên không làm đổi dữ liệu). Nếu test chung với Tony, script `40_test_checkin_partition.sql` cũng nên chạy trước baseline vì có benchmark/tạm gỡ-tạo index và tạo fixture mã âm.

---

## 2. Kịch bản test M4 (chạy lần lượt)

Quy ước: **P0** = bắt buộc PASS; **P1** = nên PASS, ghi chú nếu lỗi.  
Mỗi ca ghi lại: `MaHD`/`MaHV`/`MaGoiDM` thực tế, ảnh UI hoặc JSON API, kết quả SQL.

### Nhóm A — DM-02: Lập hóa đơn (KB-02)

#### M4-01 (P0) — Mở màn hình, kiểm tra danh mục và form

**Thao tác:**
1. Mở web, chọn nhóm **“Hóa đơn & Báo cáo”**; quan sát 3 thẻ con: **Lập hóa đơn**, **Báo cáo doanh thu**, **Tỷ lệ lấp đầy**.
2. Mở **Lập hóa đơn**, chờ danh mục tải xong; mở F12 → Console.
3. Kiểm tra dropdown **Chi nhánh**, **Nhân viên lập hóa đơn**, dòng hàng mặc định; đổi Chi nhánh `1 → 2 → 1`.

**Kỳ vọng:**
- [ ] Không lỗi console; 3 thẻ con đúng tên.
- [ ] Chi nhánh có đủ 12 chi nhánh đang hoạt động, mặc định `1 - Chi nhánh 01`.
- [ ] CN1: Nhân viên chỉ gồm `61 - NV 061 (Lễ tân)`, `73 - NV 073 (Lễ tân)`, `85 - NV 085 (Nhân viên bán hàng)`, `97 - NV 097 (Nhân viên bán hàng)`.
- [ ] Đổi sang CN2, danh sách nhân viên và tồn kho sản phẩm đổi theo CN; đổi lại CN1 khôi phục đúng.
- [ ] Dòng mặc định: Loại `Sản phẩm`, Mặt hàng hiển thị `1 - San pham 001 (470.000 đ, tồn 26)`, Số lượng `1`, Tạm tính: `470.000 đ (1 dòng)`.
- [ ] Chọn Loại `Gói dịch vụ`: danh sách 12 gói; Số lượng tự về `1` và bị khóa; Tạm tính cập nhật theo giá gói (mặc định `1.500.000 đ (1 dòng)` cho gói 1).
- [ ] Nút **+ Thêm dòng** thêm dòng động; nút **Xóa** bị khóa khi chỉ còn 1 dòng.
- [ ] `GET /api/m4/_info` trả `ok=true`, `module=M4`.

#### M4-02 (P0) — Bán lẻ khách vãng lai

**Thao tác:** Ở thẻ **Lập hóa đơn**:

| Trường | Giá trị |
| --- | --- |
| Chi nhánh | `1 - Chi nhánh 01` |
| Nhân viên lập hóa đơn | `85 - NV 085` |
| Hình thức thanh toán | `Tiền mặt` |
| Mã hội viên | để trống |
| Dòng 1 | Loại `Sản phẩm`; Mặt hàng `1 - San pham 001`; Số lượng `1` |

Bấm **Lập hóa đơn**.

**Kỳ vọng:**
- [ ] UI báo xanh: `Đã lập hóa đơn #<MaHD>: 470.000đ, thanh toán 470.000đ.`
- [ ] Bảng kết quả: Ngày lập `2026-12-27`; Chi nhánh `1 - Chi nhánh 01`; Nhân viên `85 - NV 085`; Hội viên `Khách vãng lai`; Hạng thành viên `—`; Hình thức `Tiền mặt`; Tổng tiền hàng `470.000 đ`; Giảm giá `0 đ`; Số tiền thanh toán `470.000 đ`; Điểm cộng thêm `0`; Điểm tích lũy sau giao dịch `—`.
- [ ] Chi tiết hóa đơn có 1 dòng: STT `1`, Loại `SP`, Mã hàng `1`, Tên hàng `San pham 001`, Số lượng `1`, Đơn giá `470.000`, Thành tiền `470.000`.
- [ ] Không có mục “Gói dịch vụ đã kích hoạt”.
- [ ] Tồn kho còn lại: `1 | San pham 001 | 1 | 25` (baseline `26` → `25`).
- [ ] Ghi lại `MaHD`.
- [ ] SQL xác nhận:

```sql
SELECT hd.MaHD, hd.NgayLap, hd.MaCN, hd.MaNVLap, hd.MaHV,
       hd.GiamGia, hd.HinhThucThanhToan
FROM dbo.HoaDon AS hd WHERE hd.MaHD = <MaHD>;

SELECT ct.STT, ct.SoLuong, ct.DonGia, csp.MaSP
FROM dbo.ChiTietHoaDon AS ct
JOIN dbo.ChiTietHoaDonSP AS csp ON csp.MaHD = ct.MaHD AND csp.STT = ct.STT
WHERE ct.MaHD = <MaHD>;

SELECT COUNT(*) AS SoGoi FROM dbo.GoiDaMua WHERE MaHD = <MaHD>;       -- 0
SELECT COUNT(*) AS SoDiem FROM dbo.LichSuDiem WHERE MaHD = <MaHD>;    -- 0
SELECT SoLuongTon FROM dbo.TonKho WHERE MaCN = 1 AND MaSP = 1;        -- baseline - 1
SELECT Ngay, MaCN, SoHoaDon, TongDoanhThu
FROM dbo.TongHopDoanhThuNgay
WHERE Ngay = '2026-12-27' AND MaCN = 1;                               -- +1 HĐ, +470.000
```

**Kết quả:** PASS [ ] · FAIL [ ] · `MaHD`: `______`

#### M4-03 (P0) — Khách mới mua gói (tự đăng ký hội viên trong cùng giao dịch)

**Thao tác:**
1. Chọn Chi nhánh `1`, Nhân viên `85`, Hình thức `VNPay`, **để trống Mã hội viên**.
2. Ở dòng 1 đổi Loại thành `Gói dịch vụ`; chọn Mặt hàng `1 - Gym 3 tháng (3 tháng, 1.500.000 đ)`. Kiểm tra Số lượng = `1` (bị khóa), Tạm tính: `1.500.000 đ (1 dòng)`.
3. Quan sát khối **“Thông tin khách mới (bắt buộc khi mua gói và chưa có mã hội viên)”** xuất hiện. Điền đủ các trường theo bảng dưới, sau đó xóa riêng **Họ tên hội viên** và bấm **Lập hóa đơn** → trình duyệt phải chặn do trường bắt buộc (`required`), không gửi API.
4. Nhập lại Họ tên `Khách Test Thảo` và kiểm tra các trường còn lại đúng bảng:

| Trường | Giá trị |
| --- | --- |
| Họ tên hội viên | `Khách Test Thảo` |
| Giới tính | `Nữ` |
| Ngày sinh (input date) | `1998-05-20` |
| CCCD (12 chữ số) | `999000000001` |
| Số điện thoại (10 chữ số) | `0999000001` |
| Email (tùy chọn) | `thao.test@example.com` |

5. Bấm **Lập hóa đơn**; ghi lại `MaHD`, `MaHV` mới, `MaGoiDM`.

**Kỳ vọng:**
- [ ] UI báo xanh: `Đã lập hóa đơn #<MaHD>: 1.500.000đ, thanh toán 1.500.000đ. Đã đăng ký hội viên mới #<MaHV>. Cộng 15 điểm.`
- [ ] Kết quả: Hội viên `#<MaHV> - Khách Test Thảo`; Hạng `Silver`; Hình thức `VNPay`; Tổng tiền hàng `1.500.000 đ`; Giảm giá `0 đ`; Thanh toán `1.500.000 đ`; Điểm cộng thêm `15`; Điểm tích lũy `15`.
- [ ] Chi tiết: 1 dòng `GOI`, Mã hàng `1`, Tên hàng `Gym 3 tháng`, Số lượng `1`, Đơn giá `1.500.000`, Thành tiền `1.500.000`.
- [ ] Mục “Gói dịch vụ đã kích hoạt”: `MaGoiDM=<maGoiDM>`, `MaGoi=1`, `TenGoi=Gym 3 tháng`, `ThoiHan=3`, `NgayBatDau=2026-12-27`, `NgayHetHan=2027-03-27`, `TrangThai=Còn hiệu lực`.
- [ ] Không có mục tồn kho còn lại (hóa đơn không có dòng sản phẩm).
- [ ] SQL xác nhận:

```sql
SELECT hd.MaHD, hd.MaHV, hd.NgayLap, hd.MaNVLap, hd.MaCN,
       hd.GiamGia, hd.HinhThucThanhToan
FROM dbo.HoaDon AS hd WHERE hd.MaHD = <MaHD>;

SELECT MaHV, HoTenHV, GioiTinh, NgaySinh, CCCD, SDTHV, DiemTichLuy
FROM dbo.HoiVien WHERE MaHV = <MaHV>;

SELECT * FROM dbo.GoiDaMua WHERE MaHD = <MaHD>;
SELECT * FROM dbo.LichSuDiem WHERE MaHD = <MaHD>;
SELECT dbo.fn_CoGoiHieuLuc(<MaHV>, '2026-12-27') AS CoGoi;           -- 1
SELECT Ngay, MaCN, SoHoaDon, TongDoanhThu
FROM dbo.TongHopDoanhThuNgay
WHERE Ngay = '2026-12-27' AND MaCN = 1;                              -- +1 HĐ, +1.500.000
```

**Kết quả:** PASS [ ] · FAIL [ ] · `MaHD`: `______` · `MaHV`: `______` · `MaGoiDM`: `______`

#### M4-04 (P0) — Hóa đơn hỗn hợp sản phẩm + gói cho hội viên Gold

**Mục đích:** kiểm tra hóa đơn nhiều dòng (SP + gói), giảm giá theo hạng trên toàn hóa đơn, cộng điểm theo tổng tiền hàng, trừ tồn kho và kích hoạt gói cho hội viên cũ.

**Thao tác:**
1. Chọn Chi nhánh `1`, Nhân viên `85`, Hình thức `Tiền mặt`, Mã hội viên `180` (Nguyễn Hùng Bình – Gold 5%, 466 điểm). Khối thông tin khách mới phải ẩn.
2. Dòng 1: Loại `Sản phẩm`, chọn `1 - San pham 001`, Số lượng `2`.
3. Bấm **+ Thêm dòng** để có dòng 2: đổi Loại `Gói dịch vụ`, chọn `1 - Gym 3 tháng` (Số lượng tự khóa `1`). Kiểm tra Tạm tính: `2.440.000 đ (2 dòng)`.
4. Bấm **Lập hóa đơn**; ghi lại `MaHD`, `MaGoiDM`.

**Kỳ vọng:**
- [ ] UI báo xanh: `Đã lập hóa đơn #<MaHD>: 2.440.000đ, giảm 122.000đ, thanh toán 2.318.000đ. Cộng 24 điểm.`
- [ ] Kết quả: Hội viên `#180 - Nguyễn Hùng Bình`; Hạng `Gold`; Tổng tiền hàng `2.440.000 đ`; Giảm giá `122.000 đ` (5% × 2.440.000); Số tiền thanh toán `2.318.000 đ`; Điểm cộng thêm `24` (floor(2.440.000 / 100.000)); Điểm tích lũy `490` (466 + 24, vẫn dưới ngưỡng Platinum 500).
- [ ] Chi tiết có 2 dòng: dòng 1 `SP` / `1` / `San pham 001` / SL `2` / `470.000` / `940.000`; dòng 2 `GOI` / `1` / `Gym 3 tháng` / SL `1` / `1.500.000` / `1.500.000`.
- [ ] Mục “Gói dịch vụ đã kích hoạt” có 1 gói mới của HV 180, `NgayBatDau=2026-12-27`, `NgayHetHan=2027-03-27`, `TrangThai=Còn hiệu lực`.
- [ ] Tồn kho còn lại của SP1 giảm thêm 2 so với trước ca (baseline 26 → sau M4-02 còn 25 → ca này còn `23`).
- [ ] SQL xác nhận (chú ý `TongHopDoanhThuNgay` cộng **số tiền thanh toán sau giảm**):

```sql
SELECT hd.MaHD, hd.MaHV, hd.GiamGia, hd.HinhThucThanhToan
FROM dbo.HoaDon AS hd WHERE hd.MaHD = <MaHD>;

SELECT SoLuongTon FROM dbo.TonKho WHERE MaCN = 1 AND MaSP = 1;      -- baseline - 3 (nếu đã làm M4-02)
SELECT DiemTichLuy FROM dbo.HoiVien WHERE MaHV = 180;                -- 490
SELECT * FROM dbo.LichSuDiem WHERE MaHD = <MaHD>;                    -- SoDiem = 24
SELECT * FROM dbo.GoiDaMua WHERE MaHD = <MaHD>;                      -- 1 gói của HV 180
SELECT Ngay, MaCN, SoHoaDon, TongDoanhThu
FROM dbo.TongHopDoanhThuNgay
WHERE Ngay = '2026-12-27' AND MaCN = 1;                              -- +1 HĐ, +2.318.000
```

**Kết quả:** PASS [ ] · FAIL [ ] · `MaHD`: `______` · `MaGoiDM`: `______`

#### M4-05 (P1, tùy chọn) — Bán lẻ đơn giản cho hội viên Gold

**Thao tác:** CN1, NV `97`, hình thức `Thẻ`, Mã hội viên `160` (Gold 5%, 481 điểm), dòng 1 `Sản phẩm` `San pham 001` số lượng `1`; bấm **Lập hóa đơn**.

**Kỳ vọng:**
- [ ] UI báo xanh: `Đã lập hóa đơn #<MaHD>: 470.000đ, giảm 23.500đ, thanh toán 446.500đ. Cộng 4 điểm.`
- [ ] Kết quả: Hội viên `#160 - Nguyễn Hải Bình`; Hạng `Gold`; Tổng `470.000 đ`; Giảm `23.500 đ`; Thanh toán `446.500 đ`; Điểm cộng thêm `4`; Điểm tích lũy `485`.
- [ ] Không có mục “Gói dịch vụ đã kích hoạt”; tồn SP1 giảm thêm 1.
- [ ] SQL: `HoaDon.GiamGia=23500`; `HoiVien.DiemTichLuy=485`; `TongHopDoanhThuNgay` tăng `+1 HĐ/+446.500`; `SELECT * FROM dbo.fn_TraHang_TyLeGiam(160)` vẫn trả `0.050` (chưa lên hạng mới).

**Kết quả:** PASS [ ] · FAIL [ ] · `MaHD`: `______`

#### M4-06 (P0) — Tồn kho không đủ: lỗi 50006 và rollback sạch

**Thao tác:** CN1, NV `85`, `Tiền mặt`, để trống Mã hội viên; dòng 1 chọn `Sản phẩm` `7 - San pham 007 (2.690.000 đ, tồn 23)`, Số lượng `999`; bấm **Lập hóa đơn**.

**Kỳ vọng:**
- [ ] UI báo đỏ: `Tồn kho không đủ hoặc chưa được khai báo.`
- [ ] API trả `ok=false`, `number=50006`.
- [ ] Không sinh hóa đơn mới; SQL: `HoaDon` count/max không đổi; `TonKho` SP7 CN1 vẫn `23`; `TongHopDoanhThuNgay` hôm nay không đổi; không có `ChiTietHoaDon` mồ côi.

```sql
SELECT COUNT(*) AS SoHD, MAX(MaHD) AS MaxHD FROM dbo.HoaDon;
SELECT SoLuongTon FROM dbo.TonKho WHERE MaCN = 1 AND MaSP = 7;       -- 23
SELECT SoHoaDon, TongDoanhThu
FROM dbo.TongHopDoanhThuNgay
WHERE Ngay = '2026-12-27' AND MaCN = 1;                              -- bằng trước ca
```

**Kết quả:** PASS [ ] · FAIL [ ] · Số HĐ trước/sau: `______ / ______`

#### M4-07 (P1) — Ca lỗi nghiệp vụ qua API

Thực hiện bằng curl (UI đã lọc sẵn nhân viên hợp lệ nên không chọn được nhân viên sai):

```bash
# Nhân viên là HLV (MaNVLap=13) -> 50018
curl -s -X POST http://localhost:3000/api/m4/lap-hoa-don \
  -H 'Content-Type: application/json' \
  -d '{"maCN":1,"maNVLap":13,"hinhThucThanhToan":"Tiền mặt","dong":[{"loai":"SP","maSP":1,"soLuong":1}]}'

# Khách mới dùng CCCD của người khác (HV 40051), SĐT mới -> 50014
curl -s -X POST http://localhost:3000/api/m4/lap-hoa-don \
  -H 'Content-Type: application/json' \
  -d '{"maCN":1,"maNVLap":85,"hinhThucThanhToan":"Tiền mặt","maHV":null,"hoTenHV":"Khách Trùng","gioiTinh":"Nam","ngaySinh":"1990-01-01","cccd":"999999999901","sdtHV":"0999000009","dong":[{"loai":"GOI","maGoi":1,"soLuong":1}]}'
```

> Lệnh 2 dùng CCCD `999999999901` đang thuộc hồ sơ HV 40051; nếu DB đã đổi, chọn một CCCD bất kỳ đang tồn tại.

**Kỳ vọng:**
- [ ] Lệnh 1: `ok=false`, `error="Nhân viên lập hóa đơn không hợp lệ."`, `number=50018`; không có hóa đơn/tồn kho thay đổi.
- [ ] Lệnh 2: `ok=false`, `error="SĐT hoặc CCCD trùng với hồ sơ của người khác."`, `number=50014`; không tạo hóa đơn, không tạo hội viên, không tạo gói, không trừ tồn.
- [ ] SQL sau 2 lệnh: count `HoaDon`, `HoiVien`, `GoiDaMua` không tăng so với trước.

**Kết quả:** a [ ] b [ ] · PASS [ ] · FAIL [ ]

---

### Nhóm B — DM-14: Báo cáo doanh thu & đối soát (KB-10, KT-03)

#### M4-08 (P0) — Báo cáo doanh thu tháng 06/2026 CN1 (kỳ quá khứ)

**Thao tác:** Mở thẻ **Báo cáo doanh thu**; kiểm tra giá trị mặc định; nếu cần đặt lại:
- Từ ngày: `2026-06-01`; Đến ngày: `2026-06-30`; Cấp độ: `Tháng`; Chi nhánh: `1 - Chi nhánh 01`.
- Bấm **Xem báo cáo**.

**Kỳ vọng:**
- [ ] Thanh tóm tắt: `Tổng doanh thu: 1.146.350.000 đ · Tổng số hóa đơn: 343 · Số dòng: 1`.
- [ ] Bảng gồm 1 dòng: Mã CN `1`; Cấp độ `THANG`; Kỳ báo cáo `2026-06-01`; Số hóa đơn `343`; Tổng doanh thu `1.146.350.000`.
- [ ] SQL khớp tuyệt đối với bảng tổng hợp và với tính lại từ hóa đơn gốc:

```sql
EXEC dbo.usp_BaoCao_DoanhThu
    @TuNgay = '2026-06-01', @DenNgay = '2026-06-30',
    @CapDo = N'THANG', @MaCN = 1;

SELECT COUNT(*) AS SoDong, SUM(SoHoaDon) AS TongHD, SUM(TongDoanhThu) AS TongDT
FROM dbo.TongHopDoanhThuNgay
WHERE MaCN = 1 AND Ngay BETWEEN '2026-06-01' AND '2026-06-30';
-- Kỳ vọng: 18 dòng ngày, 343 HĐ, 1.146.350.000

SELECT COUNT(*) AS SoHoaDon, SUM(x.TongTien) AS TongDoanhThu
FROM (
    SELECT hd.MaHD,
           SUM(CAST(ct.SoLuong AS DECIMAL(18,0)) * ct.DonGia) - hd.GiamGia AS TongTien
    FROM dbo.HoaDon AS hd
    JOIN dbo.ChiTietHoaDon AS ct ON ct.MaHD = hd.MaHD
    WHERE hd.MaCN = 1
      AND hd.NgayLap BETWEEN '2026-06-01' AND '2026-06-30'
    GROUP BY hd.MaHD, hd.GiamGia
) AS x;
-- Kỳ vọng: 343 HĐ, 1.146.350.000 (giảm giá trừ đúng 1 lần/hóa đơn)
```

**Kết quả:** PASS [ ] · FAIL [ ]

#### M4-09 (P0) — Báo cáo doanh thu ngày 27/12/2026 CN1 sau các hóa đơn test

**Thao tác:** Đặt Từ ngày = Đến ngày = `2026-12-27`; Cấp độ `Ngày`; Chi nhánh `1 - Chi nhánh 01`; bấm **Xem báo cáo**.

**Kỳ vọng:** kết quả bằng **baseline `TongHopDoanhThuNgay` CN1 hôm nay** cộng delta các hóa đơn đã lập thành công:

| Nguồn | Số HĐ | Doanh thu cộng thêm |
| --- | --- | --- |
| Baseline tham chiếu (trước test) | 21 | 79.365.000 |
| M4-02 bán lẻ khách vãng lai | +1 | +470.000 |
| M4-03 khách mới mua gói | +1 | +1.500.000 |
| M4-04 hỗn hợp HV Gold (2.440.000 − 122.000) | +1 | +2.318.000 |
| M4-05 (nếu chạy) HV Gold SP1 (470.000 − 23.500) | +1 | +446.500 |
| **Kỳ vọng sau M4-02..04** | **24** | **83.653.000** |
| **Kỳ vọng nếu chạy thêm M4-05** | **25** | **84.099.500** |

- [ ] UI hiển thị đúng tổng theo bảng trên; bảng có 1 dòng Mã CN `1`, Cấp độ `NGAY`, Kỳ báo cáo `2026-12-27`, Số hóa đơn / Tổng doanh thu tương ứng.
- [ ] Ca lỗi M4-06/M4-07 không làm thay đổi số.
- [ ] SQL xác nhận bằng cả bảng tổng hợp và tính lại từ `HoaDon`:

```sql
SELECT Ngay, MaCN, SoHoaDon, TongDoanhThu
FROM dbo.TongHopDoanhThuNgay
WHERE MaCN = 1 AND Ngay = '2026-12-27';

SELECT COUNT(*) AS SoHoaDon, SUM(x.TongTien) AS TongDoanhThu
FROM (
    SELECT hd.MaHD,
           SUM(CAST(ct.SoLuong AS DECIMAL(18,0)) * ct.DonGia) - hd.GiamGia AS TongTien
    FROM dbo.HoaDon AS hd
    JOIN dbo.ChiTietHoaDon AS ct ON ct.MaHD = hd.MaHD
    WHERE hd.MaCN = 1 AND hd.NgayLap = '2026-12-27'
    GROUP BY hd.MaHD, hd.GiamGia
) AS x;
```

**Kết quả:** PASS [ ] · FAIL [ ] · Số HĐ/DT thực tế: `______ / ______`

#### M4-10 (P0) — Nút “Đối soát dữ liệu” (minh chứng KT-03)

**Thao tác:** Ở form **Báo cáo doanh thu**, đặt kỳ `2026-06-01..2026-06-30`; bấm **Đối soát dữ liệu**. Sau đó đặt kỳ `2026-12-27..2026-12-27`; bấm lại **Đối soát dữ liệu**.

**Kỳ vọng:**
- [ ] UI báo xanh: `Không có chênh lệch doanh thu trong khoảng 2026-06-01 → 2026-06-30.`
- [ ] UI báo xanh: `Không có chênh lệch doanh thu trong khoảng 2026-12-27 → 2026-12-27.`
- [ ] Không hiển thị bảng dòng lệch (`rows=[]`, `khop=true` trong API).
- [ ] Lưu ý: nút đối soát chỉ dùng `tuNgay`, `denNgay` (không lọc theo chi nhánh/cấp độ) và kiểm tra toàn bộ chi nhánh.
- [ ] SQL gọi trực tiếp trả 0 dòng:

```sql
EXEC dbo.usp_DoiSoat_DoanhThu @TuNgay = '2026-06-01', @DenNgay = '2026-06-30';
EXEC dbo.usp_DoiSoat_DoanhThu @TuNgay = '2026-12-27', @DenNgay = '2026-12-27';
```

**Kết quả:** PASS [ ] · FAIL [ ]

#### M4-11 (P1) — Lọc tất cả chi nhánh & ca lỗi tham số

**Thao tác & kỳ vọng:**
- [ ] Kỳ `2026-06-01..2026-06-30`, cấp `THANG`, chọn Chi nhánh `Tất cả chi nhánh` → báo cáo trả 12 dòng (mỗi CN 1 dòng); tóm tắt `Tổng doanh thu: 19.127.970.000 đ · Tổng số hóa đơn: 4.109 · Số dòng: 12`; đối chiếu SQL:

```sql
SELECT COUNT(DISTINCT MaCN) AS SoChiNhanh, SUM(SoHoaDon) AS TongHD, SUM(TongDoanhThu) AS TongDT
FROM dbo.TongHopDoanhThuNgay
WHERE Ngay BETWEEN '2026-06-01' AND '2026-06-30';
-- Kỳ vọng: 12 chi nhánh, 4.109 HĐ, 19.127.970.000
```

- [ ] Đặt Từ ngày `2026-06-30`, Đến ngày `2026-06-01` → UI báo đỏ `Khoảng thời gian không hợp lệ.`; không hiển thị bảng kết quả cũ.
- [ ] Gọi API với cấp độ sai (chỉ test bằng curl):

```bash
curl -s "http://localhost:3000/api/m4/bao-cao-doanh-thu?tuNgay=2026-06-01&denNgay=2026-06-30&capDo=TUAN&maCN=1"
```

Kỳ vọng: `ok=false`, `error="capDo phải là NGAY, THANG, QUY hoặc NAM."`.

**Kết quả:** a [ ] b [ ] c [ ] · PASS [ ] · FAIL [ ]

---

### Nhóm C — DM-15: Báo cáo tỷ lệ lấp đầy theo khung giờ (KB-10, KT-03)

#### M4-12 (P0) — Báo cáo tháng 06/2026 CN1

**Thao tác:** Mở thẻ **Tỷ lệ lấp đầy** (tiêu đề **Báo cáo mức sử dụng phòng**); đặt Từ ngày `2026-06-01`, Đến ngày `2026-06-30`, Chi nhánh `1 - Chi nhánh 01`; bấm **Xem báo cáo**.

**Kỳ vọng:**
- [ ] Tóm tắt: `Số dòng: 24 · Khung giờ cao điểm: 02:00–03:00 tại Chi nhánh 01 — 5,4%`.
- [ ] Bảng có 24 dòng, khung giờ từ `00:00–01:00` đến `23:00–24:00`; cột: Mã CN, Chi nhánh, Khung giờ, Số hội viên có mặt, Tỷ lệ lấp đầy (%).
- [ ] Dòng cao nhất được tô sáng (`class=hl`): Mã CN `1`, Chi nhánh `Chi nhánh 01`, Khung giờ `02:00–03:00`, Số hội viên `324`, Tỷ lệ hiển thị `5,4` (API trả `TyLeLapDay=5.4`, tương đương `5,40`).
- [ ] Kiểm tra công thức: `324 × 100 / 30 ngày / 200 sức chứa = 5,40%`.
- [ ] SQL xác nhận: đọc bảng tổng hợp và đối chiếu dữ liệu gốc từ `fn_LapDayTheoGio`:

```sql
EXEC dbo.usp_BaoCao_TyLeLapDay
    @TuNgay = '2026-06-01', @DenNgay = '2026-06-30', @MaCN = 1;

SELECT Gio, SUM(SoHoiVien) AS SoHoiVienCoMat,
       CAST(SUM(SoHoiVien) * 100.0 / 30 / cn.SucChua AS DECIMAL(9,2)) AS TyLeLapDay
FROM dbo.TongHopLapDayGio AS f
JOIN dbo.ChiNhanh AS cn ON cn.MaCN = f.MaCN
WHERE f.MaCN = 1 AND f.Ngay BETWEEN '2026-06-01' AND '2026-06-30'
GROUP BY f.Gio, cn.SucChua
ORDER BY TyLeLapDay DESC, Gio;
-- Dòng đầu kỳ vọng: Gio=2, SoHoiVienCoMat=324, TyLeLapDay=5.40

-- KT-03: hai cách tính (từ CheckIn gốc vs bảng tổng hợp) phải cho cùng kết quả
;WITH Live AS (
    SELECT MaCN, Gio, SUM(SoHoiVien) AS SoHoiVien
    FROM dbo.fn_LapDayTheoGio('2026-06-01', '2026-06-30')
    GROUP BY MaCN, Gio
), SumTable AS (
    SELECT MaCN, Gio, SUM(SoHoiVien) AS SoHoiVien
    FROM dbo.TongHopLapDayGio
    WHERE Ngay BETWEEN '2026-06-01' AND '2026-06-30'
    GROUP BY MaCN, Gio
)
SELECT COUNT(*) AS SoDongLech
FROM Live AS l
FULL OUTER JOIN SumTable AS t ON t.MaCN = l.MaCN AND t.Gio = l.Gio
WHERE ISNULL(l.SoHoiVien, 0) <> ISNULL(t.SoHoiVien, 0);
-- Kỳ vọng: 0
```

**Kết quả:** PASS [ ] · FAIL [ ]

#### M4-13 (P0) — Báo cáo ngày 27/12/2026 CN1 & đối chiếu tích hợp check-in M3

**Thao tác:** Đặt Từ ngày = Đến ngày = `2026-12-27`, Chi nhánh `1`, bấm **Xem báo cáo**. Đối chiếu các khung giờ `20:00–21:00`, `21:00–22:00`, `22:00–23:00`.

> Ngày 27/12 là ngày hiện tại nên `fn_LapDayTheoGio` tính các lượt chưa check-out đến `SYSDATETIME()`; số lấp đầy hôm nay thay đổi theo giờ chạy. Luôn chụp baseline ngay trước ca test và so sánh delta trong thời gian ngắn; nếu test ngày khác, thay ngày tương ứng. Nếu baseline đã gồm thao tác M3 trước đó, cộng dồn theo nguyên tắc +1 ở giờ tương ứng.

**Kỳ vọng (tính theo baseline chụp trước test và các thao tác M3 đã chạy):**

| Mốc | Giờ 20 | Giờ 21 | Giờ 22 | Ghi chú |
| --- | --- | --- | --- | --- |
| Baseline tham chiếu | 60 (`30,0%`) | 63 (`31,5%`) | 67 (`33,5%`) | Trước mọi thao tác test |
| Chỉ làm DM-02 (M4-02..05) | không đổi | không đổi | không đổi | Hóa đơn không làm thay đổi lấp đầy |
| Sau M3-01/M3-03 của Tony (HV1 vào 20:00, ra 20:30) | `+1` → 61 (`30,5%`) | không đổi | không đổi | Chỉ tính giờ 20 vì đã ra trước 21:00 |
| Sau INT-01 (HV mới vào 21:00, ra 21:30) | 61 | `+1` → 64 (`32,0%`) | không đổi | Dùng HV mới tạo ở M4-03 |

- [ ] Bảng hiển thị đúng các giá trị theo mốc đã thực hiện; tổng số dòng `24`; dòng cao nhất vẫn là giờ 22 (trừ khi có dữ liệu khác làm thay đổi).
- [ ] Các ca lỗi M3 (50305, 50308, 50309, quét lặp IGNORED) và ca M4-06/M4-07 không làm tăng lượt ở bất kỳ giờ nào.
- [ ] SQL đối chiếu trực tiếp:

```sql
SELECT MaCN, Gio, SoHoiVien
FROM dbo.fn_LapDayTheoGio('2026-12-27', '2026-12-27')
WHERE MaCN = 1 AND Gio IN (20, 21, 22)
ORDER BY Gio;

EXEC dbo.usp_BaoCao_TyLeLapDay
    @TuNgay = '2026-12-27', @DenNgay = '2026-12-27', @MaCN = 1;
```

**Kết quả:** PASS [ ] · FAIL [ ] · baseline/cuối: `______`

#### M4-14 (P1) — Lọc tất cả chi nhánh & ca lỗi tham số

**Thao tác & kỳ vọng:**
- [ ] Chọn Chi nhánh `Tất cả chi nhánh`, kỳ `2026-06-01..2026-06-30` → bảng trả `288` dòng (`12 CN × 24 giờ`); tóm tắt cao nhất toàn hệ thống: `Khung giờ cao điểm: 20:00–21:00 tại Chi nhánh 08 — 5,77%` (Mã CN 8, `KhungGio=20`, `SoHoiVienCoMat=346`, `TyLeLapDay=5.77`).
- [ ] Đặt Từ ngày `2026-06-30`, Đến ngày `2026-06-01` → UI báo đỏ `Khoảng thời gian không hợp lệ.`
- [ ] SQL đối chiếu số dòng tất cả chi nhánh:

```sql
EXEC dbo.usp_BaoCao_TyLeLapDay
    @TuNgay = '2026-06-01', @DenNgay = '2026-06-30', @MaCN = NULL;
-- Kỳ vọng: 288 dòng (12 chi nhánh × 24 khung giờ); dòng cao nhất:
-- MaCN = 8, KhungGio = 20, SoHoiVienCoMat = 346, TyLeLapDay = 5.77
```

**Kết quả:** a [ ] b [ ] · PASS [ ] · FAIL [ ]

---

## 3. Kiểm chứng tích hợp với M3 (Tony) — kiểm tra chéo

Chỉ chạy sau khi cả hai đã làm các ca tương ứng; ghi kết quả vào biên bản chung (chi tiết thao tác M3 xem `docs/kich_ban_test_Tony_M3.md`).

### INT-01 (P0) — Mua gói ở M4 → hội viên mới check-in được ngay ở M3

1. Sau M4-03, ghi lại `MaHV_MOI`, `MaGoiDM`.
2. SQL:

```sql
SELECT dbo.fn_CoGoiHieuLuc(<MaHV_MOI>, '2026-12-27') AS CoGoi;   -- 1
SELECT MaGoiDM, MaHV, MaGoi, NgayBatDau, NgayHetHan, TrangThai
FROM dbo.GoiDaMua WHERE MaGoiDM = <MaGoiDM>;
-- Kỳ vọng: Còn hiệu lực, NgayHetHan = 2027-03-27
```

3. Tony chạy DM-05 với `MaHV = <MaHV_MOI>`, CN `1`, thao tác `Tự động (Vào / Ra)`, thời gian `2026-12-27T21:00`, thiết bị để trống → check-in thành công (`QR00101`); sau đó `Check-out (Ra)` lúc `2026-12-27T21:30`.
4. Kiểm tra DM-15 CN1 ngày 27/12: giờ 21 tăng đúng `+1` lượt (theo bảng ở M4-13); DM-14 ngày 27/12 **không đổi** do check-in.

**Kết quả:** PASS [ ] · FAIL [ ] · `MaHV_MOI`: `______`

### INT-02 (P0) — Hóa đơn ở M4 → DM-14/DM-15 cập nhật đúng, đối soát 0 lệch

- [ ] Sau M4-02..05, DM-14 ngày 27/12 tăng đúng số HĐ và doanh thu sau giảm tương ứng từng hóa đơn (M4-09).
- [ ] `TongHopDoanhThuNgay` được cập nhật trong cùng transaction của `usp_ThanhToan_HoaDon`; không cần gọi `usp_TongHop_DoanhThu`.
- [ ] Bấm **Đối soát dữ liệu** kỳ 27/12/2026 báo 0 lệch; SQL `usp_DoiSoat_DoanhThu` trả 0 dòng.
- [ ] DM-15 ngày 27/12 chỉ thay đổi sau các ca check-in M3 (không đổi do hóa đơn).

**Kết quả:** PASS [ ] · FAIL [ ]

### INT-03 (P1) — Tác động độc lập giữa DM-02 và DM-15 / DM-05 và DM-14

- [ ] Trước khi Tony check-in: sau M4-02..05, báo cáo lấp đầy ngày 27/12 CN1 giữ nguyên baseline (M4-13 dòng “Chỉ làm DM-02”).
- [ ] Sau khi Tony check-in/check-out: báo cáo doanh thu ngày 27/12 CN1 giữ nguyên số sau hóa đơn (M4-09).

**Kết quả:** PASS [ ] · FAIL [ ]

---

## 4. Kiểm chứng KT-03 bằng script SQL & số liệu

### 4.1. Chạy bộ test sales tự rollback

```bash
docker exec -i fitlife-mssql2022 /opt/mssql-tools18/bin/sqlcmd \
  -S localhost -U sa -P 'Demo@2026' -C -d FitLifeHub \
  -i /dev/stdin < scripts/04_tests/20_test_sales.sql
```

(hoặc copy file vào container rồi chạy `-i /tmp/20_test_sales.sql`)

**Kỳ vọng:**
- [ ] S1..S14 đều `PASS`.
- [ ] Dòng tổng kết cuối: `== TONG KET SALES: PASS = 14, FAIL = 0, CAN XAC NHAN = 0 ==`.
- [ ] Lưu output vào minh chứng KT-03 (dự kiến `docs/log_kt03.md` hoặc file log của nhóm).

### 4.2. Đối chiếu số liệu báo cáo

- [ ] Doanh thu tháng 06/2026 CN1: báo cáo = bảng tổng hợp = tính lại từ `HoaDon` + `ChiTietHoaDon` = `343` HĐ / `1.146.350.000`.
- [ ] Đối soát `usp_DoiSoat_DoanhThu` các kỳ đã test = 0 dòng lệch.
- [ ] Lấp đầy tháng 06/2026 CN1: `usp_BaoCao_TyLeLapDay` = `TongHopLapDayGio` = `fn_LapDayTheoGio` (0 dòng lệch); cao nhất khung giờ 2: `324` / `5,40%`.
- [ ] Tỷ lệ tính đúng công thức `số hội viên có mặt × 100 / số ngày / SucChua`.
- [ ] Ghi chú: báo cáo KT-03 còn yêu cầu đo `STATISTICS IO/TIME`/Actual Plan và so sánh baseline → sau tối ưu (logical reads, thời gian giảm, hai cấu hình trả cùng kết quả). Phần web app xác nhận đúng chức năng và cùng kết quả; số đo hiệu năng lấy từ log/script đo của KT-03.

---

## 5. Tiêu chí PASS và biên bản

### 5.1. Checklist tổng hợp

| Mã | Nội dung ngắn | Ưu tiên | Kết quả | Bằng chứng |
| --- | --- | --- | --- | --- |
| M4-01 | Smoke UI + danh mục + `/api/m4/_info` | P0 | [ ] PASS [ ] FAIL | |
| M4-02 | Bán lẻ khách vãng lai 470.000, tồn −1 | P0 | [ ] PASS [ ] FAIL | MaHD: |
| M4-03 | Khách mới mua gói 1.500.000 → HV mới + gói + 15 điểm | P0 | [ ] PASS [ ] FAIL | MaHD/MaHV: |
| M4-04 | Hỗn hợp SP + gói HV Gold: giảm 5%, +24 điểm | P0 | [ ] PASS [ ] FAIL | MaHD: |
| M4-05 | Bán lẻ HV Gold SP1: giảm 23.500, +4 điểm | P1 | [ ] PASS [ ] FAIL | MaHD: |
| M4-06 | Tồn kho không đủ → 50006 + rollback | P0 | [ ] PASS [ ] FAIL | |
| M4-07 | API lỗi NV 50018 / trùng 50014 | P1 | [ ] PASS [ ] FAIL | |
| M4-08 | DM-14 tháng 06/2026: 343 HĐ / 1.146.350.000 | P0 | [ ] PASS [ ] FAIL | |
| M4-09 | DM-14 ngày 27/12 tăng đúng delta | P0 | [ ] PASS [ ] FAIL | |
| M4-10 | Đối soát 0 dòng lệch (tháng 6 + ngày 27/12) | P0 | [ ] PASS [ ] FAIL | |
| M4-11 | DM-14 tất cả CN / ngày đảo / capDo sai | P1 | [ ] PASS [ ] FAIL | |
| M4-12 | DM-15 tháng 06/2026: 24 dòng, giờ 2 = 324 / 5,40% | P0 | [ ] PASS [ ] FAIL | |
| M4-13 | DM-15 ngày 27/12 + tăng đúng theo check-in | P0 | [ ] PASS [ ] FAIL | |
| M4-14 | DM-15 tất cả CN 288 dòng / ngày đảo | P1 | [ ] PASS [ ] FAIL | |
| INT-01 | M4 mua gói → M3 check-in được | P0 | [ ] PASS [ ] FAIL | MaHV: |
| INT-02 | Hóa đơn → DM-14 cập nhật, đối soát 0 lệch | P0 | [ ] PASS [ ] FAIL | |
| INT-03 | Tác động độc lập DM-02 ↔ DM-15, DM-05 ↔ DM-14 | P1 | [ ] PASS [ ] FAIL | |
| SQL | `20_test_sales.sql` PASS 14 / FAIL 0 | P0 | [ ] PASS [ ] FAIL | |

### 5.2. Điều kiện kết luận

- [ ] Toàn bộ ca **P0** PASS, không còn FAIL chưa xử lý.
- [ ] Các hóa đơn thành công có đủ `HoaDon` + `ChiTietHoaDon` (+ `ChiTietHoaDonSP`/`Goi`), trừ tồn đúng, tạo gói/điểm đúng; hóa đơn lỗi không để lại dữ liệu rác và không làm thay đổi tồn kho/doanh thu.
- [ ] Báo cáo doanh thu khớp bảng tổng hợp và dữ liệu gốc; đối soát 0 lệch; không phải gọi nạp lại tổng hợp thủ công.
- [ ] Báo cáo lấp đầy khớp dữ liệu gốc; tỷ lệ đúng công thức; tích hợp check-in M3 phản ánh đúng vào DM-15.
- [ ] Có đủ minh chứng: output `20_test_sales.sql` PASS 14/0, kết quả SQL đối chiếu, ảnh UI/JSON cho các ca P0, xác nhận chéo với Tony (INT-01..03).

**Ghi chú đối chiếu báo cáo / điểm cần thống nhất:**

- Báo cáo 5.3 còn tên cũ/outdate; đã liệt kê ánh xạ tên thực tế ở mục 0.
- UI hiển thị số thập phân theo `vi-VN` (ví dụ `5,4` / `5,77`) trong khi SQL/API trả `5.4` / `5.77`; giá trị tương đương, không phải lỗi. Nếu muốn hiển thị 2 chữ số thập phân (`5,40`) cần chỉnh định dạng UI — ghi nhận để nhóm quyết định.
- Báo cáo KB-10 mô tả "hiện mất hơn 1 phút" ở cách cũ; trên web app mục tiêu là trả nhanh nhờ bảng tổng hợp (riêng ngày hiện tại chưa tổng hợp thì `usp_BaoCao_TyLeLapDay` tính trực tiếp từ `CheckIn` theo thiết kế).

**Ghi chú sự cố / người xử lý:**

| Mã ca | Hiện tượng | Nguyên nhân nghi ngờ | Người xử lý | Trạng thái |
| --- | --- | --- | --- | --- |
| | | | | |
