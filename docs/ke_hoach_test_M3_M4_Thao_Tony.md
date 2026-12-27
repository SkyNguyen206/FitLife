# Kế hoạch test tích hợp M3 + M4 — Thảo & Tony

Ngày lập: 27/12/2026  
Căn cứ: `docs/Phan_cong_GĐ2.md`, `docs/Báo cáo GĐ 2.md`, `app/routes/module3.js`, `app/routes/module4.js`, `app/public/js/module3.js`, `app/public/js/module4.js`, `scripts/02_programmability/20_procs_sales.sql`, `scripts/02_programmability/40_procs_checkin_report.sql`.

Mục tiêu buổi test: kiểm chứng hai module chạy đúng trên UI và API, dữ liệu M3 → M4 khớp nhau (check-in → tỷ lệ lấp đầy; hóa đơn → doanh thu; mua gói → quyền vào cổng), các ca lỗi rollback sạch, và có đủ minh chứng cho KT-03 (Thảo chủ trì) / KT-01 phần check-in (Tony chủ trì).

---

## 1. Phạm vi và phân vai test

| DM | KB / KT | Chủ trì nghiệp vụ | Người chạy test | Người kiểm chứng chéo | Đối tượng CSDL / API chính |
| --- | --- | --- | --- | --- | --- |
| DM-05 | KB-05 / KT-01 (check-in) | Tony | Tony | Thảo | `sp_GhiNhanCheckInOut`, bảng phân vùng `CheckIn`, `fn_CoGoiHieuLuc`; `POST /api/m3/check-in-out` |
| DM-06 | KB-06 / KT-05 | Tony | Tony | Thảo | `sp_DatLichPT`, `LichHenPT`, trigger chống trùng lịch; `POST /api/m3/dat-lich-pt` |
| DM-07 | KB-07 / KT-05 | Tony | Tony | Thảo | `sp_HuyDoiLichPT`; `POST /api/m3/huy-doi-lich-pt` |
| DM-08 | KB-07 | Tony | Tony | Thảo | `sp_HoanThanhDanhGiaPT`, `DanhGiaHLV`; `POST /api/m3/hoan-thanh-danh-gia-pt` |
| DM-02 | KB-02 / KT-03 | Thảo | Thảo | Tony | `usp_ThanhToan_HoaDon` + TVP `dbo.tvp_DongHoaDon`; `POST /api/m4/lap-hoa-don` |
| DM-14 | KB-10 / KT-03 | Thảo (Tony hỗ trợ KB-10/KT-03) | Thảo | Tony | `usp_BaoCao_DoanhThu`, `TongHopDoanhThuNgay`; `GET /api/m4/bao-cao-doanh-thu` |
| DM-14 (đối soát) | KT-03 | Thảo | Thảo | Tony | `usp_DoiSoat_DoanhThu`; `GET /api/m4/doi-soat-doanh-thu` |
| DM-15 | KB-10 / KT-03 | Thảo (Tony hỗ trợ KB-10/KT-03) | Thảo | Tony | `usp_BaoCao_TyLeLapDay`, `fn_LapDayTheoGio`, `TongHopLapDayGio`; `GET /api/m4/bao-cao-ty-le-lap-day` |

**Ba điểm tích hợp bắt buộc kiểm tra:**

1. **DM-02 → DM-05:** hóa đơn mua gói của khách mới tạo `GoiDaMua` còn hiệu lực ngay trong ngày → `fn_CoGoiHieuLuc` trả 1 → hội viên mới check-in được ngay (INT-01).
2. **DM-05 → DM-15:** một lượt check-in trong ngày chưa có trong `TongHopLapDayGio` phải được `fn_LapDayTheoGio` tính trực tiếp và làm tăng đúng 1 lượt / đúng khung giờ trong báo cáo lấp đầy (M4-10, INT-01).
3. **DM-02 → DM-14:** hóa đơn vừa lập cập nhật `TongHopDoanhThuNgay` trong cùng transaction, xuất hiện ngay ở báo cáo ngày và `usp_DoiSoat_DoanhThu` trả 0 dòng lệch (M4-06, M4-07, INT-02).

Ngoài phạm vi: không test sâu DM-01/DM-03 (Thuộc M2 — Thiên); chỉ kiểm tra các bảng M2 bị ảnh hưởng gián tiếp khi DM-02 mua gói khách mới.

---

## 2. Môi trường và chuẩn bị dữ liệu

### 2.1. Khởi động và kiểm tra nhanh

```bash
cd app
npm start          # hoặc node server.js; sửa backend phải restart, sửa file tĩnh chỉ cần Ctrl+F5
```

- Web: `http://localhost:3000`
- DB: container `fitlife-mssql2022`, database `FitLifeHub`, user `sa`, mật khẩu `Demo@2026` (chỉ dùng trong buổi demo, không đưa vào báo cáo).
- Lệnh SQL mẫu:

```bash
docker exec -i fitlife-mssql2022 /opt/mssql-tools18/bin/sqlcmd \
  -S localhost -U sa -P 'Demo@2026' -C -d FitLifeHub -W -s '|' -Q "<câu lệnh SQL>"
```

- Kiểm tra API sống:

```bash
curl -s http://localhost:3000/api/m3/_info
curl -s http://localhost:3000/api/m4/_info
```

### 2.2. Chụp baseline trước khi test UI/API

**Bắt buộc chạy sau T01/T02 (SQL regression), trước mọi thao tác làm thay đổi dữ liệu.** Ghi lại kết quả vào log test.

```sql
SET NOCOUNT ON;
SELECT SYSDATETIME() AS ThoiDiemChup;

-- Hóa đơn & doanh thu hôm nay tại CN1
SELECT COUNT(*) AS SoHD, MAX(MaHD) AS MaxHD,
       SUM(CASE WHEN NgayLap = CAST(SYSDATETIME() AS DATE) THEN 1 ELSE 0 END) AS HDHomNay
FROM dbo.HoaDon;

SELECT Ngay, MaCN, TongDoanhThu, SoHoaDon
FROM dbo.TongHopDoanhThuNgay
WHERE Ngay = CAST(SYSDATETIME() AS DATE) AND MaCN = 1;

-- Tồn kho sản phẩm 1 tại CN1
SELECT MaSP, SoLuongTon
FROM dbo.TonKho
WHERE MaCN = 1 AND MaSP = 1;

-- Lượt check-in đang mở của các hội viên mẫu
SELECT MaHV, MaCheckIn, MaCN, MaThietBi,
       CONVERT(VARCHAR(19), ThoiGianVao, 120) AS ThoiGianVao,
       CONVERT(VARCHAR(19), ThoiGianRa, 120) AS ThoiGianRa
FROM dbo.CheckIn
WHERE MaHV IN (1, 8) AND ThoiGianRa IS NULL;

-- Lấp đầy CN1 hôm nay (phần chưa tổng hợp, tính trực tiếp)
SELECT MaCN, Gio, SoHoiVien
FROM dbo.fn_LapDayTheoGio(CAST(SYSDATETIME() AS DATE), CAST(SYSDATETIME() AS DATE))
WHERE MaCN = 1
ORDER BY Gio;
```

**Giá trị tham chiếu tại thời điểm lập kế hoạch (27/12/2026 ~22:12):**

| Hạng mục | Giá trị tham chiếu |
| --- | --- |
| Chi nhánh 1 | `SucChua = 200`, giờ mở `06:00–22:00`, đang hoạt động |
| Nhân viên bán hàng/lễ tân CN1 | `61`, `73` (Lễ tân); `85`, `97` (Nhân viên bán hàng) |
| Sản phẩm 1 tại CN1 | Giá `470.000`, tồn `26` (sau các test M4 trước đó) |
| Gói dịch vụ 1 | Gym 3 tháng, giá `1.500.000`, thời hạn 3 tháng |
| Hóa đơn CN1 ngày 27/12 | `21` hóa đơn / `79.365.000` (21 HĐ gồm 2 HĐ test `#90009`, `#90011` trước đó) |
| Lấp đầy CN1 ngày 27/12 | 24 dòng; giờ 20 = `60`, giờ 21 = `63`, giờ 22 = `67` (cao nhất 33,5%) |
| `fn_CoGoiHieuLuc` ngày 27/12 | HV `1` = 1; HV `8` = 0; HV `140` = 1 |
| Báo cáo doanh thu tháng 06/2026 CN1 | 343 HĐ / `1.146.350.000`, kỳ `2026-06-01` |
| Báo cáo lấp đầy tháng 06/2026 CN1 | 24 dòng, cao nhất giờ 2 = 324 lượt / `5,40%` |
| Gói PT mẫu | `MaGoiDM=78352` (HV 31414, còn 21 buổi, HH 12/01/2027); `MaGoiDM=78350` (HV 31402, còn 21 buổi, HH 04/04/2027) |
| HLV mẫu CN1 | `MaNV=13`; `fn_XacDinhChiNhanhTaiNgay(13,'2026-12-28') = 1`; chưa có lịch đặt ngày 28/12 |
| Thiết bị CN1 | `QR00101`…`QR00105` (mặc định tự chọn `QR00101` nếu bỏ trống) |

> Mọi số trên chỉ để đối chiếu nhanh. **Luôn dùng giá trị baseline chụp lại ngay trước khi test** và tính delta theo baseline thực tế, vì mỗi lần test tạo dữ liệu mới thì số liệu ngày 27/12 thay đổi.

### 2.3. Dữ liệu mẫu dùng cho test

- **Khách lẻ:** `MaHV = null`, sản phẩm `MaSP=1`, số lượng 1, CN1, nhân viên `85`.
- **Khách mới mua gói:** dùng CCCD/SĐT chưa tồn tại; gợi ý:
  - Họ tên: `Khách Test M4 M3`
  - Giới tính: `Nữ`, ngày sinh `1998-05-20`
  - CCCD `999000000001`, SĐT `0999000001`, email `thaotony@example.com`
  - Gói `MaGoi=1`, số lượng 1, hình thức `VNPay`, nhân viên `85`, CN1.
  - Nếu CCCD/SĐT đã tồn tại (chạy lại lần 2), đổi đuôi số để tránh lỗi trùng `50014`; không xóa hội viên cũ giữa buổi demo.
- **Hội viên mẫu check-in:** `MaHV=1` (có gói còn hiệu lực, không có lượt check-in đang mở) và `MaHV=8` (không có gói hiệu lực).
- **PT:** `MaGoiDM=78352` và `78350`, HLV `13`, CN1, ngày `2026-12-28` (chưa có lịch HLV 13).

### 2.4. Lưu ý tác động dữ liệu

- Test UI/API trên DB demo sẽ **ghi dữ liệu thật**: hóa đơn, tồn kho, hội viên/gói mới, check-in, lịch PT, đánh giá. Không reset DB giữa chừng nếu chưa ghi đủ bằng chứng; nếu cần demo sạch, backup trước hoặc chạy lại bộ reset sau khi kết thúc test.
- `scripts/04_tests/20_test_sales.sql` tự mở transaction/ROLLBACK từng ca, không để lại dữ liệu bán hàng; vẫn nên chạy trước baseline.
- `scripts/04_tests/40_test_checkin_partition.sql` có benchmark tạm gỡ/tạo lại index và tạo fixture mã âm; chạy trước baseline, sau đó kiểm tra lại partition/index còn nguyên.
- Không gọi `usp_TongHop_DoanhThu` hay job tổng hợp thủ công để “sửa” số liệu trong lúc test; mục tiêu là chứng minh transaction `usp_ThanhToan_HoaDon` cập nhật đúng và đối soát trả 0 dòng lệch.

---

## 3. Thứ tự thực hiện buổi test (~60–70 phút)

| Bước | Thời lượng | Việc làm | Người điều khiển | Đầu ra |
| --- | --- | --- | --- | --- |
| 1 | 5–10' | T00 health check; T01–T02 chạy SQL regression; chụp baseline T0 | Thảo + Tony | Log T00–T02, baseline |
| 2 | 10–15' | M4-01→M4-04: DM-02 bán lẻ + khách mới mua gói | Thảo | MaHD, MaHV mới, tồn kho, doanh thu sau |
| 3 | 10–15' | INT-01: dùng MaHV mới check-in ở M3-01/M3-02/M3-03; kiểm tra M4-10 delta lấp đầy; M3-04/M3-05 ca lỗi | Tony + Thảo | MaCheckIn, delta DM-15 |
| 4 | 15' | M3-06→M3-11: đặt lịch, chống trùng, đổi/hủy, hoàn thành/đánh giá | Tony | MaLichHen, trạng thái, đánh giá |
| 5 | 10–15' | M4-05→M4-11: DM-14, đối soát, DM-15; INT-02/INT-03 | Thảo + Tony | Số báo cáo, 0 dòng lệch |
| 6 | 10' | NEG-01→NEG-04: rollback/lỗi nghiệp vụ; ghi biên bản PASS/FAIL | Thảo + Tony | Log đầy đủ, ký xác nhận |

---

## 4. Bộ test case

Quy ước: **P0** = bắt buộc PASS trước khi demo; **P1** = nên PASS, nếu lỗi phải ghi rõ và thống nhất cách xử lý.

### 4.1. Smoke và SQL regression

| Mã | Ưu tiên | Người chạy | Thao tác / dữ liệu | Kết quả mong đợi & đối chiếu |
| --- | --- | --- | --- | --- |
| T00 | P0 | Thảo + Tony | Gọi `GET /api/m3/_info`, `GET /api/m4/_info`; mở web, kiểm tra 4 tab M3 và 3 tab M4 render, không lỗi console; M4 DM-02 tải được chi nhánh/nhân viên/sản phẩm/gói | `ok=true`; `/api/m3/_info` có `sp_GhiNhanCheckInOut`, `sp_DatLichPT`, `sp_HuyDoiLichPT`, `sp_HoanThanhDanhGiaPT`; `/api/m4/_info` có `usp_ThanhToan_HoaDon`, `usp_BaoCao_DoanhThu`, `usp_BaoCao_TyLeLapDay`, `usp_DoiSoat_DoanhThu`; UI không lỗi |
| T01 | P0 | Thảo | Chạy `scripts/04_tests/20_test_sales.sql` | Kết quả cuối: `PASS = 14, FAIL = 0` (có thể còn `CAN XAC NHAN = 1` của S1); lưu output làm minh chứng KT-03 |
| T02 | P0 | Tony | Chạy `scripts/04_tests/40_test_checkin_partition.sql` | Kết quả cuối: `KET QUA M3: PASS=4, FAIL=0`; T1 partition đạt, T3 check-in/anti-bounce/50308/check-out đạt, T4 PT/overbooking/đánh giá đạt; lưu output KT-01/KT-05 |

### 4.2. M3 — Check-in & Lịch PT (Tony chạy, Thảo đối chiếu SQL/API)

| Mã | Ưu tiên | Thao tác / dữ liệu | Kết quả mong đợi & đối chiếu |
| --- | --- | --- | --- |
| M3-01 | P0 | **DM-05 check-in:** CN1, `MaHV=1`, `loaiThaoTac=AUTO`, `thoiGian=2026-12-27T20:00`, thiết bị để trống | API `action=CHECKIN`; UI báo “Check-in thành công…”; SQL: đúng 1 dòng mới `CheckIn` của HV1, `MaCN=1`, `ThoiGianVao=2026-12-27 20:00`, `ThoiGianRa IS NULL`, `MaThietBi='QR00101'` |
| M3-02 | P0 | **DM-05 quét lặp:** lặp lại M3-01 cùng HV1/CN1/AUTO với `thoiGian=2026-12-27T20:00:30` (trong vòng 60 giây) | API `action=IGNORED`; UI báo “Quét lặp trong vòng 60 giây… bỏ qua.”; số dòng `CheckIn` của HV1 ngày 27/12 không tăng |
| M3-03 | P0 | **DM-05 check-out:** CN1, `MaHV=1`, `loaiThaoTac=OUT`, `thoiGian=2026-12-27T20:30` | API `action=CHECKOUT`; SQL: đúng dòng check-in M3-01 được cập nhật `ThoiGianRa=2026-12-27 20:30`, không tạo dòng mới |
| M3-04 | P1 | **DM-05 từ chối quyền vào cổng:** CN1, `MaHV=8`, `loaiThaoTac=AUTO`, `thoiGian=2026-12-27T20:00` | Lỗi `50305`: “Hội viên không có gói tập còn hiệu lực để vào cổng.”; không có dòng `CheckIn` mới của HV8 ngày 27/12 |
| M3-05 | P1 | **DM-05 thiết bị sai chi nhánh:** CN1, `MaHV=8` hoặc HV1, `maThietBi='QR00201'` (thiết bị CN khác), `thoiGian=2026-12-27T20:00` | Lỗi `50309`: thiết bị không thuộc CN1/không hoạt động; không ghi `CheckIn` |
| M3-06 | P0 | **DM-06 đặt lịch PT hợp lệ (lịch A):** `MaGoiDM=78352`, `MaHLV=13`, `MaCN=1`, `thoiGianBatDau=2026-12-28T18:00`, `thoiLuongPhut=60` | Thành công, sinh `MaLichHen` mới; SQL: HV 31414, HLV 13, CN1, bắt đầu `2026-12-28 18:00`, kết thúc `19:00`, `TrangThai='Đã đặt'`; UI hiển thị đúng **18:00** (không bị lệch múi giờ) |
| M3-07 | P0 | **DM-06 chống overbooking:** `MaGoiDM=78350`, `MaHLV=13`, `MaCN=1`, `thoiGianBatDau=2026-12-28T18:30` (trùng lịch A 18:00–19:00), 60 phút | Lỗi `50318`: “KT-05: HLV đã có lịch đặt trùng khung giờ này.”; không tạo lịch mới, số lịch HLV13 ngày 28/12 vẫn là 1 |
| M3-08 | P0 | **DM-07 đổi lịch A:** `MaLichHen` của A, `hanhDong=DOI`, `thoiGianBatDauMoi=2026-12-28T19:30`, `thoiLuongPhut=60`, để trống HLV/CN mới | Thành công; SQL: cùng `MaLichHen`, giờ `19:30–20:30`, HLV 13, CN1, trạng thái `Đã đặt` |
| M3-09 | P1 | **DM-07 hủy lịch (lịch B):** đặt lịch B `MaGoiDM=78350`, HLV 13, CN1, `2026-12-28T21:00`, 60 phút; sau đó `hanhDong=HUY` cho B | Đặt B thành công; hủy thành công; SQL: lịch B `TrangThai='Hủy'`; khung giờ 21:00 được giải phóng (có thể đặt lại nếu cần) |
| M3-10 | P0 | **DM-08 hoàn thành & đánh giá A:** `MaLichHen` của A, `diemDanhGia=5`, `nhanXet="Buổi tập hiệu quả"` | Thành công; SQL: lịch A `TrangThai='Đã hoàn thành'`; có đúng 1 dòng `DanhGiaHLV` cho A với `DiemDanhGia=5`, `NhanXet` đã nhập |
| M3-11 | P1 | **DM-08 ca lỗi:** đánh giá lại A lần 2; thử hoàn thành/đánh giá lịch B đã hủy; thử điểm 6 | Đánh giá lại A → lỗi `50332` (RB-79); B đã hủy → lỗi `50331`; điểm ngoài 1–5 → lỗi `50330`; không phát sinh `DanhGiaHLV` thứ 2 |

### 4.3. M4 — Hóa đơn & Báo cáo (Thảo chạy, Tony đối chiếu SQL/API)

| Mã | Ưu tiên | Thao tác / dữ liệu | Kết quả mong đợi & đối chiếu |
| --- | --- | --- | --- |
| M4-01 | P0 | Mở tab **Lập hóa đơn**; đổi chi nhánh 1 → 2 → 1 | Dropdown nhân viên chỉ còn nhân viên đang công tác tại CN được chọn; sản phẩm hiển thị tồn theo CN; gói dịch vụ hiển thị đủ 12 gói; không lỗi console |
| M4-02 | P0 | **DM-02 bán lẻ khách vãng lai:** CN1, nhân viên `85`, `Tiền mặt`, để trống mã HV, thêm dòng `SP` `MaSP=1`, số lượng `1`, bấm **Lập hóa đơn** | Sinh hóa đơn mới (ghi `MaHD`); biên bản: tổng tiền hàng `470.000`, giảm `0`, thanh toán `470.000`, điểm `0`; bảng tồn kho sau `MaSP=1` giảm đúng 1 so baseline (tham chiếu 26→25); SQL: có `HoaDon` + `ChiTietHoaDon` + `ChiTietHoaDonSP`, `TonKho` giảm 1, không tạo `GoiDaMua`/`LichSuDiem`; `TongHopDoanhThuNgay` CN1 hôm nay tăng +1 HĐ và +470.000 |
| M4-03 | P0 | **DM-02 khách mới mua gói:** CN1, nhân viên `85`, `VNPay`, để trống mã HV, thêm dòng `GOI` `MaGoi=1` | Khi có dòng GOI và chưa có mã HV, khối **Thông tin khách mới** hiện ra; thử bỏ trống họ tên/CCCD/SĐT thấy trình duyệt chặn `required`; điền dữ liệu mục 2.3 và submit: thành công, hiển thị `#m4Dm02KhachMoi`; kết quả có `maKhachMoi=true`, `MaHV` mới; tổng `1.500.000`, giảm `0`, thanh toán `1.500.000`, cộng `15` điểm; `goiDaMua`: `MaGoi=1`, `NgayBatDau=2026-12-27`, `NgayHetHan=2027-03-27`, `TrangThai='Còn hiệu lực'`; SQL: có `HoiVien` mới + `LichSuDiem` + `GoiDaMua`, `fn_CoGoiHieuLuc(MaHV mới,'2026-12-27')=1`; doanh thu CN1 hôm nay tăng thêm +1 HĐ và +1.500.000 |
| M4-04 | P1 | *(Tùy chọn, chỉ chạy sau khi đã chốt delta INT-02)* **DM-02 hội viên Gold:** mã HV `140`, CN1, `Thẻ`, dòng `SP` `MaSP=1` SL 1 | Kiểm tra giảm giá Gold 5% trên UI: tổng `470.000`, giảm `23.500`, thanh toán `446.500`, điểm cộng `4`; tồn kho giảm 1; nếu chạy phải cộng delta này vào kỳ vọng DM-14 ngày 27/12 |
| M4-05 | P0 | **DM-14 kỳ quá khứ:** nhập từ `2026-06-01`, đến `2026-06-30`, cấp `THANG`, chi nhánh `1`, bấm xem báo cáo | UI hiển thị tổng doanh thu `1.146.350.000`, tổng HĐ `343`, 1 dòng `MaCN=1`, `CapDoBaoCao=THANG`, `KyBaoCao=2026-06-01`; so khớp SQL `SUM(ct.SoLuong*ct.DonGia)-GiamGia` theo HĐ trong kỳ = báo cáo |
| M4-06 | P0 | **DM-14 kỳ hôm nay:** từ `2026-12-27`, đến `2026-12-27`, cấp `NGAY`, chi nhánh `1` | Kết quả = baseline T0 + delta M4-02 (+1 HĐ/+470.000) + M4-03 (+1 HĐ/+1.500.000); với baseline tham chiếu 21 HĐ / 79.365.000 → kỳ vọng **23 HĐ / 81.335.000**; `KyBaoCao=2026-12-27`; SQL `TongHopDoanhThuNgay` CN1 ngày 27/12 khớp UI và bằng tính lại từ `HoaDon`+`ChiTietHoaDon` |
| M4-07 | P0 | **Đối soát KT-03:** ở DM-14 bấm nút **Đối soát dữ liệu** với kỳ `2026-06-01..2026-06-30`; lặp lại kỳ `2026-12-27..2026-12-27` | `khop=true`, `rows=[]`; UI báo xanh “Không có chênh lệch doanh thu trong khoảng …”; không có bảng dòng lệch; SQL gọi trực tiếp `usp_DoiSoat_DoanhThu` cũng 0 dòng |
| M4-08 | P1 | **DM-14 ca lỗi:** từ ngày `2026-06-30`, đến `2026-06-01`; sau đó cấp `TUAN` | Lỗi `50020` “Khoảng thời gian không hợp lệ.” / “Cấp độ báo cáo không hợp lệ.”; UI hiện lỗi, không hiển thị bảng cũ sai |
| M4-09 | P0 | **DM-15 kỳ tháng 06/2026:** từ `2026-06-01` đến `2026-06-30`, chi nhánh `1`, xem báo cáo | 24 dòng giờ `00:00–01:00` … `23:00–24:00`; dòng cao nhất `KhungGio=2` (hiển thị `02:00–03:00`): `SoHoiVienCoMat=324`, `TyLeLapDay=5,40%`; dòng cao nhất được highlight; kiểm tra công thức `324*100/30/200 = 5,40` |
| M4-10 | P0 | **DM-15 kỳ hôm nay + tích hợp check-in:** trước/sau M3-01 (HV1 check-in giờ 20) và INT-01 (HV mới check-in giờ 21), gọi báo cáo `2026-12-27..2026-12-27`, CN1 | Trước test: giờ 20 = 60 (`30,00%`), giờ 21 = 63 (`31,50%`) theo baseline. Sau M3-01: giờ 20 = 61 (`30,50%`, +1 lượt/+0,5 điểm %). Sau INT-01: giờ 21 = 64 (`32,00%`); check-out trong cùng giờ không làm mất lượt đã tính của giờ đó; dòng cao nhất vẫn là giờ 22 (nếu chưa có thay đổi khác) |
| M4-11 | P1 | **DM-15 lọc tất cả chi nhánh / ca lỗi:** để trống chi nhánh, xem tháng 06/2026; thử khoảng ngày đảo ngược | Bỏ trống chi nhánh trả về dữ liệu của nhiều chi nhánh, không chỉ CN1; khoảng ngày đảo ngược trả lỗi `50020` và UI báo lỗi |

### 4.4. Test tích hợp trọng tâm

| Mã | Ưu tiên | Người chạy | Kịch bản | Kết quả mong đợi |
| --- | --- | --- | --- | --- |
| INT-01 | P0 | Thảo tạo dữ liệu, Tony check-in | Sau M4-03 (khách mới mua gói), dùng `MaHV` mới ở DM-05: CN1, `loaiThaoTac=AUTO`, `thoiGian=2026-12-27T21:00`, thiết bị để trống; sau đó `OUT` lúc `21:30` (cùng ngày) | Check-in thành công ngay trong ngày mua gói nhờ `GoiDaMua` do DM-02 tạo (`fn_CoGoiHieuLuc=1`); `CheckIn` có dòng mới `MaHV` mới, `MaCN=1`, giờ vào `21:00`, giờ ra `21:30`; DM-15 CN1 hôm nay tăng đúng +1 lượt ở giờ 21 (63→64, `31,50%→32,00%`) và không tăng giờ khác; DM-14 không đổi vì check-in |
| INT-02 | P0 | Thảo chạy báo cáo, Tony đối chiếu SQL | Sau M4-02 + M4-03, kiểm tra DM-14 ngày 27/12 CN1 và bấm đối soát; Tony chạy SQL đối chiếu `HoaDon`/`ChiTietHoaDon` với `TongHopDoanhThuNgay` và `usp_DoiSoat_DoanhThu` | Doanh thu báo cáo tăng đúng `470.000 + 1.500.000 = 1.970.000`, số HĐ tăng đúng 2; `TongHopDoanhThuNgay` khớp dữ liệu gốc; đối soát 0 dòng; không cần gọi `usp_TongHop_DoanhThu` |
| INT-03 | P1 | Cả hai | Kiểm tra chéo tác động độc lập: sau M4-02/M4-03 nhưng trước check-in, DM-15 ngày 27/12 phải giữ nguyên baseline; sau khi check-in/check-out M3, DM-14 ngày 27/12 phải giữ nguyên số sau hóa đơn (không đổi do check-in) | DM-02 không làm thay đổi số lượt lấp đầy khi chưa có check-in; DM-05 không làm thay đổi doanh thu; chỉ đúng luồng dữ liệu tương ứng tác động báo cáo tương ứng |

### 4.5. Ca lỗi / rollback (ưu tiên kiểm chứng giao dịch)

| Mã | Ưu tiên | Thao tác / dữ liệu | Kết quả mong đợi & đối chiếu |
| --- | --- | --- | --- |
| NEG-01 | P0 | **Thiếu tồn kho:** DM-02 CN1, NV `85`, `Tiền mặt`, khách lẻ, dòng `SP` `MaSP=7` SL `999` (qua UI hoặc curl `POST /api/m4/lap-hoa-don`) | Lỗi `50006` “Tồn kho không đủ hoặc chưa được khai báo.”; không tạo `HoaDon`, tồn `MaSP=7` không đổi, doanh thu/tổng HĐ không đổi; không có chi tiết/điểm phát sinh |
| NEG-02 | P0 | **Rollback khách mới + gói + dòng lỗi:** gọi API DM-02 với khách mới CCCD `999000000002`, SĐT `0999000002`, `MaGoi=1` và thêm dòng `SP` `MaSP=999999` (sản phẩm không tồn tại) | Lỗi `50017` “Sản phẩm hoặc gói dịch vụ không tồn tại.”; sau lỗi: không có `HoiVien` với CCCD vừa nhập, không tăng `HoaDon`, không có `GoiDaMua`/`LichSuDiem` mới, tồn kho/doanh thu không đổi (toàn bộ giao dịch rollback) |
| NEG-03 | P1 | **Thiếu thông tin khách mới:** gọi API DM-02 với `maHV=null`, dòng `GOI` `MaGoi=1`, không gửi họ tên/CCCD/SĐT; thử thêm CCCD sai định dạng/ SĐT sai định dạng | API trả lỗi rõ ràng (ví dụ “Mua gói dịch vụ cần nhập họ tên khách hàng.” / CCCD 12 chữ số / SĐT 10 chữ số bắt đầu bằng 0); không tạo dữ liệu; trên UI các trường bắt buộc chặn submit khi thiếu |
| NEG-04 | P1 | **Dữ liệu đầu vào DM-02 sai:** `maNVLap=13` (HLV, không phải bán hàng/lễ tân) tại CN1; `hinhThucThanhToan='Bitcoin'`; dòng `GOI` với `soLuong=2` | Lần lượt lỗi `50018` (nhân viên không hợp lệ), lỗi validate hình thức thanh toán, lỗi “số lượng gói phải bằng 1”; không có hóa đơn nào được tạo |

---

## 5. Biên bản kết quả và tiêu chí kết luận

### 5.1. Mẫu ghi kết quả

Tạo `docs/log_test_M3_M4_Thao_Tony.md` trong buổi test với các cột:

| Mã test | Kết quả (PASS/FAIL) | Bằng chứng | Ghi chú / người xử lý |
| --- | --- | --- | --- |
| T00…NEG-04 |  | Ảnh UI, JSON `curl`, kết quả `sqlcmd`, mã `MaHD`/`MaHV`/`MaCheckIn`/`MaLichHen` |  |

Bằng chứng tối thiểu cần lưu:

- Output `T01` (`PASS = 14, FAIL = 0`) và `T02` (`KET QUA M3: PASS=4, FAIL=0`).
- JSON/UI kết quả M4-03 (có `MaHD`, `MaHV`, `goiDaMua`, `tonKhoSau`).
- Kết quả SQL trước/sau cho tồn kho, `TongHopDoanhThuNgay`, `TongHopLapDayGio`/`fn_LapDayTheoGio`, `usp_DoiSoat_DoanhThu` (0 dòng).
- Ảnh hoặc JSON DM-14 tháng 06/2026 và DM-14 ngày 27/12/2026; DM-15 tháng 06/2026 và DM-15 ngày 27/12 trước/sau check-in.
- Bằng chứng rollback NEG-01/NEG-02: đếm số dòng trước/sau ở `HoaDon`, `TonKho`, `HoiVien`/`GoiDaMua` tương ứng.
- Ghi nhận rõ trạng thái timezone M3-06: DB và UI phải cùng hiển thị `2026-12-28 18:00`, không lệch giờ.

### 5.2. Điều kiện PASS toàn buổi test

- [ ] Tất cả test **P0** PASS, không có FAIL chưa xử lý.
- [ ] T01/T02 đạt đúng số PASS/FAIL như mục 4.1.
- [ ] DM-02 tạo hóa đơn đúng tiền, đúng tồn kho, đúng gói/điểm; các ca lỗi rollback không để lại dữ liệu treo.
- [ ] DM-14 tháng 06/2026 đúng 343 HĐ / 1.146.350.000; kỳ ngày 27/12 tăng đúng delta hóa đơn test; đối soát 0 dòng lệch.
- [ ] DM-15 tháng 06/2026 đủ 24 giờ, cao nhất giờ 2 = 5,40%; DM-15 ngày 27/12 phản ánh đúng +1 lượt check-in mới ở đúng giờ (INT-01).
- [ ] PT M3: đặt lịch đúng giờ VN, chống overbooking `50318`, đổi/hủy đúng trạng thái, hoàn thành + đánh giá đúng và chặn đánh giá lần 2 `50332`.
- [ ] Không phát sinh lỗi 500 ngoài dự kiến; thông báo UI khớp mã lỗi/ý nghĩa SQL.

### 5.3. Rủi ro cần theo dõi khi chạy

1. **Sai ngày chạy:** kế hoạch đánh số ngày 27/12/2026; nếu chạy ngày khác, thay mọi ngày test bằng ngày hiện tại của DB (`CAST(SYSDATETIME() AS DATE)`) và chụp lại baseline. Khi chạy sát nửa đêm, dừng test, sang ngày mới phải chụp lại baseline và dùng ngày mới cho hóa đơn/check-in.
2. **Lệch múi giờ M3:** nếu M3-06 lưu/ hiển thị 11:00 hoặc 01:00 thay vì 18:00 → FAIL, kiểm tra xử lý `datetime-local` ở `app/routes/module3.js` trước khi demo.
3. **Dữ liệu demo bị thay đổi:** các hóa đơn/check-in/lịch test là dữ liệu thật; nếu muốn demo lại từ đầu, dùng backup trước buổi test hoặc chạy lại quy trình reset/deploy; không xóa lẻ dòng tổng hợp vì sẽ làm lệch đối soát.
4. **Chạy script benchmark M3:** chỉ chạy T02 khi không có người khác dùng chung DB; sau T02 kiểm tra lại partition và các index M3 đã được tạo lại đầy đủ.
5. **Không lẫn DM của người khác:** DM-01/DM-03/DM-04 thuộc M2; DM-06…08 test ở đây là phần Tony chủ trì, Thảo chỉ đối chiếu chéo để đảm bảo không ảnh hưởng báo cáo M4.
