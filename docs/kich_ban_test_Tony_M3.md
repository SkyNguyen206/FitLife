# Kịch bản test Web App — Tony (M3: Check-in & Lịch PT)

Ngày lập: 27/12/2026  
Người thực hiện: Tony (chủ trì) · Người kiểm chứng chéo: Thảo  
Phạm vi đối chiếu báo cáo: **KB-05, KB-06, KB-07** · **KT-01 (phần check-in), KT-05** · **DM-05, DM-06, DM-07, DM-08** (Chương 1, 4, 5 — `docs/Báo cáo GĐ 2.md`).

Mục tiêu: test trực tiếp trên web app rằng các chức năng M3 hoạt động đúng mô tả trong báo cáo, gọi đúng thủ tục SQL đã cài, xử lý đúng ca lỗi và có dữ liệu để đối chiếu với M4 (Thảo).

---

## 0. Đối chiếu báo cáo ↔ web app ↔ SQL

| Mã | KB / KT trong báo cáo | Màn hình web | API | Thủ tục / đối tượng SQL thực tế | File nguồn |
| --- | --- | --- | --- | --- | --- |
| DM-05 | KB-05 · KT-01 phần check-in | **Vào phòng tập và lịch huấn luyện → Ghi nhận vào / ra** | `POST /api/m3/check-in-out` | `dbo.sp_GhiNhanCheckInOut`, bảng phân vùng `dbo.CheckIn`, `fn_CoGoiHieuLuc`, filtered unique index `IX_Filtered_CheckIn_MaHV_DangMo` | `app/routes/module3.js`, `scripts/02_programmability/40_procs_checkin_report.sql` |
| DM-06 | KB-06 · KT-05 | **… → Đặt lịch huấn luyện** | `POST /api/m3/dat-lich-pt` | `dbo.sp_DatLichPT`, `fn_XacDinhChiNhanhTaiNgay`, `fn_SoBuoiPTConLai`, trigger `trg_LichHenPT_ChongTrungLich`, index chống trùng lịch | như trên |
| DM-07 | KB-07 · KT-05 | **… → Đổi hoặc hủy lịch** | `POST /api/m3/huy-doi-lich-pt` | `dbo.sp_HuyDoiLichPT` | như trên |
| DM-08 | KB-07 · KT-05 | **… → Hoàn thành & đánh giá** | `POST /api/m3/hoan-thanh-danh-gia-pt` | `dbo.sp_HoanThanhDanhGiaPT`, bảng `dbo.DanhGiaHLV` | như trên |
| KIỂM CHỨNG | KT-01, KT-05 | Mục 5 bên dưới | — | `scripts/04_tests/40_test_checkin_partition.sql` | script test SQL |

**Báo cáo nói gì (tóm tắt để đối chiếu):**

- **KB-05:** quét QR check-in/check-out; quét lặp trong 60 giây thì bỏ qua; mỗi hội viên tối đa một lượt mở; đang có lượt mở ở chi nhánh khác thì từ chối; hội viên không có gói còn hiệu lực thì không được vào.
- **KB-06:** đặt lịch PT 1-1; kiểm tra HLV công tác đúng chi nhánh tại ngày đặt (RB-21); chống trùng lịch HLV/overbooking; trạng thái ban đầu “Đã đặt”.
- **KB-07:** hủy/đổi lịch đang “Đã đặt”; hoàn thành buổi tập và đánh giá 1–5 một lần cho mỗi lịch; chặn đánh giá lần 2, đánh giá lịch đã hủy, điểm ngoài 1–5.
- **KT-01 / KT-05:** script kiểm chứng SQL phải cho `KET QUA M3: PASS=4, FAIL=0`; các số đo logical reads baseline → sau tối ưu ghi lại theo output script (đối chiếu bảng trong báo cáo mục 4.3).
- Tên thủ tục trong báo cáo mục 5.3 (`sp_GhiNhanCheckInOut`, `sp_DatLichPT`, `sp_HuyDoiLichPT`, `sp_HoanThanhDanhGiaPT`) **khớp** đối tượng thực tế đã cài.

---

## 1. Chuẩn bị môi trường

### 1.1. Khởi động

```bash
cd app
npm start          # hoặc node server.js; nếu sửa backend phải restart server
```

- Mở web: `http://localhost:3000`
- Kiểm tra API sống:

```bash
curl -s http://localhost:3000/api/m3/_info
```

Kỳ vọng: `ok=true`, `module=M3`, có 4 endpoint DM-05..DM-08 và các thủ tục tương ứng.

- Lệnh SQL (dùng cho mọi phần kiểm tra DB):

```bash
docker exec -i fitlife-mssql2022 /opt/mssql-tools18/bin/sqlcmd \
  -S localhost -U sa -P 'Demo@2026' -C -d FitLifeHub -W -s '|' -Q "<câu lệnh SQL>"
```

> DB dùng chung: test trên UI/API sẽ **ghi dữ liệu thật** (check-in, lịch hẹn, đánh giá). Không xoá dữ liệu giữa chừng; nếu muốn chạy lại từ đầu, dùng backup hoặc script reset/deploy của nhóm.

### 1.2. Chụp baseline trước khi test

Ghi lại kết quả vào log test. Ngày tham chiếu dưới đây là **27/12/2026** (ngày hiện tại của DB); nếu test ngày khác, thay ngày bằng `CAST(SYSDATETIME() AS DATE)`.

```sql
SET NOCOUNT ON;
SELECT SYSDATETIME() AS ThoiDiemChup;

-- Quyền vào cổng của hội viên mẫu
SELECT dbo.fn_CoGoiHieuLuc(1, '2026-12-27') AS HV1_CoGoi,
       dbo.fn_CoGoiHieuLuc(8, '2026-12-27') AS HV8_CoGoi;

-- Lượt check-in đang mở của hội viên mẫu (kỳ vọng: rỗng)
SELECT MaCheckIn, MaHV, MaCN, MaThietBi,
       CONVERT(VARCHAR(19), ThoiGianVao, 120) AS ThoiGianVao,
       CONVERT(VARCHAR(19), ThoiGianRa, 120) AS ThoiGianRa
FROM dbo.CheckIn
WHERE MaHV IN (1, 8) AND ThoiGianRa IS NULL;

-- Lịch HLV 13 ngày 28/12/2026 (kỳ vọng: 0 dòng)
SELECT MaLichHen, MaHV, MaGoiDM, MaHLV, MaCN, ThoiGianBatDau, ThoiGianKetThuc, TrangThai
FROM dbo.LichHenPT
WHERE MaHLV = 13 AND ThoiGianBatDau >= '2026-12-28' AND ThoiGianBatDau < '2026-12-29';

-- Gói PT mẫu dùng để đặt lịch
SELECT * FROM dbo.fn_SoBuoiPTConLai(78352);   -- kỳ vọng: SoBuoiConLai=21, SoBuoiCoTheDat=21
SELECT * FROM dbo.fn_SoBuoiPTConLai(78350);   -- kỳ vọng: SoBuoiConLai=21, SoBuoiCoTheDat=21

-- Nếu cần test KB-05 chi nhánh khác: hội viên có lượt mở ở CN khác
SELECT TOP (1) MaCheckIn, MaHV, MaCN, ThoiGianVao
FROM dbo.CheckIn
WHERE MaHV = 25 AND ThoiGianRa IS NULL;
```

**Giá trị tham chiếu lúc lập kịch bản (27/12/2026 ~22:20):**

| Hạng mục | Giá trị |
| --- | --- |
| Hội viên `MaHV=1` (Trần Minh An) | Có gói còn hiệu lực (`fn_CoGoiHieuLuc=1`), không có lượt check-in mở |
| Hội viên `MaHV=8` | Không có gói còn hiệu lực (`fn_CoGoiHieuLuc=0`), không có lượt mở |
| Hội viên `MaHV=25` | Có lượt check-in mở tại **CN11** từ 27/11/2026 (dùng test khác chi nhánh) |
| Chi nhánh 1 | `SucChua=200`, hoạt động; thiết bị tự chọn khi bỏ trống: `QR00101` |
| Thiết bị CN2 | `QR00201` (dùng test sai thiết bị) |
| Gói PT mẫu | `MaGoiDM=78352` (HV 31414, hết hạn 12/01/2027, còn 21 buổi); `MaGoiDM=78350` (HV 31402, hết hạn 04/04/2027, còn 21 buổi) |
| HLV mẫu | `MaNV=13`, `fn_XacDinhChiNhanhTaiNgay(13,'2026-12-28')=1`; ngày 28/12 chưa có lịch |
| Lịch hẹn PT | Chỉ kiểm tra bằng HLV 13, CN1, ngày 28/12/2026 |

> Nếu baseline khác (ví dụ đã có người test trước tạo lịch HLV 13 ngày 28/12), chọn ngày/giờ trống khác và thay nhất quán trong toàn bộ kịch bản.

---

## 2. Kịch bản test M3 (chạy lần lượt)

Quy ước: **P0** = bắt buộc PASS; **P1** = nên PASS, ghi chú nếu lỗi.  
Mỗi ca nên ghi lại: mã check-in / mã lịch hẹn thực tế, ảnh UI hoặc JSON API, kết quả SQL.

### Nhóm A — DM-05: Check-in / Check-out (KB-05, KT-01)

#### M3-01 (P0) — Mở màn hình và kiểm tra dữ liệu nền

**Thao tác:**
1. Mở web, chọn nhóm **“Vào phòng tập và lịch huấn luyện”**.
2. Lần lượt mở 4 thẻ: **Ghi nhận vào / ra**, **Đặt lịch huấn luyện**, **Đổi hoặc hủy lịch**, **Hoàn thành & đánh giá**.
3. Bấm **Xem lượt gần đây** ở tab Ghi nhận vào / ra.

**Kỳ vọng:**
- [ ] 4 thẻ hiển thị đúng form, không lỗi console (F12 → Console trắng).
- [ ] Bảng gần đây hiển thị các cột: Mã CI, Mã HV, Hội viên, Mã CN, Chi nhánh, Mã TB, Thiết bị, Giờ vào, Giờ ra.
- [ ] API `GET /api/m3/_info` trả `ok=true` và đủ 4 thủ tục `sp_GhiNhanCheckInOut`, `sp_DatLichPT`, `sp_HuyDoiLichPT`, `sp_HoanThanhDanhGiaPT`.

#### M3-02 (P0) — Check-in hợp lệ bằng AUTO (DM-05)

**Thao tác:** Tab **Ghi nhận vào / ra**, nhập:

| Trường | Giá trị |
| --- | --- |
| Mã hội viên | `1` |
| Mã chi nhánh | `1` |
| Thao tác | `Tự động (Vào / Ra)` |
| Thời gian | `2026-12-27T20:00` (ô `datetime-local`; trình duyệt hiển thị theo vùng) |
| Mã thiết bị | để trống |

Bấm **Ghi nhận**.

> Các ô ngày giờ trên UI là `datetime-local`, nhập theo dạng `YYYY-MM-DDTHH:mm` (ví dụ `2026-12-27T20:00`).

**Kỳ vọng:**
- [ ] UI báo xanh: “Check-in thành công cho hội viên #1 tại chi nhánh #1 (thiết bị QR00101).”
- [ ] Bảng lượt gần đây của HV1 có dòng mới: Mã HV = `1`, Mã CN = `1`, Mã TB = `QR00101`, Giờ vào = `2026-12-27 20:00:00`, Giờ ra = `NULL`.
- [ ] Ghi lại `MaCheckIn` mới (ví dụ `#xxxxx`).
- [ ] SQL xác nhận đúng 1 dòng mới:

```sql
SELECT MaCheckIn, MaHV, MaCN, MaThietBi, ThoiGianVao, ThoiGianRa
FROM dbo.CheckIn
WHERE MaHV = 1
ORDER BY MaCheckIn DESC;
```

**Kết quả:** PASS [ ] · FAIL [ ] · Mã check-in: `______`

#### M3-03 (P0) — Quét lặp trong vòng 60 giây bị bỏ qua (DM-05, KB-05)

**Thao tác:** Giữ nguyên HV1, CN1, thao tác `Tự động (Vào / Ra)`; nhập thời gian `2026-12-27T20:00` (trùng giờ vào; ô nhập chỉ có phút nên `DATEDIFF(SECOND)=0`, nằm trong khoảng 0–59 giây); bấm **Ghi nhận**.

**Kỳ vọng:**
- [ ] UI báo: “Quét lặp trong vòng 60 giây cho hội viên #1 — bỏ qua.”
- [ ] SQL: số dòng `CheckIn` của HV1 không tăng; dòng vừa tạo ở M3-02 vẫn có `ThoiGianRa IS NULL`; API trả `action=IGNORED`.

```sql
SELECT COUNT(*) AS SoDong_CheckIn_HV1
FROM dbo.CheckIn WHERE MaHV = 1 AND ThoiGianVao = '2026-12-27 20:00:00';
-- Kỳ vọng: 1
```

**Kết quả:** PASS [ ] · FAIL [ ]

#### M3-04 (P0) — Check-out đúng chi nhánh (DM-05, KB-05)

**Thao tác:** HV `1`, CN `1`, Thao tác **`Check-out (Ra)`**, Thời gian `2026-12-27T20:30`, Mã thiết bị để trống; bấm **Ghi nhận**.

**Kỳ vọng:**
- [ ] UI báo: “Check-out thành công cho hội viên #1 (lượt #<MaCheckIn>).”
- [ ] Bảng gần đây: dòng của HV1 có Giờ vào `2026-12-27 20:00:00`, Giờ ra `2026-12-27 20:30:00`; không sinh dòng mới.
- [ ] SQL: đúng 1 dòng vừa được cập nhật; `CheckIn` của HV1 ngày 27/12 chỉ tăng 1 dòng so với baseline.

```sql
SELECT MaCheckIn, MaHV, MaThietBi, ThoiGianVao, ThoiGianRa
FROM dbo.CheckIn
WHERE MaHV = 1 AND ThoiGianVao >= '2026-12-27' AND ThoiGianVao < '2026-12-28'
ORDER BY ThoiGianVao DESC;
```

**Kết quả:** PASS [ ] · FAIL [ ]

#### M3-05 (P0) — Từ chối hội viên không có gói còn hiệu lực (KB-05, KB-04)

**Thao tác:** HV `8`, CN `1`, Thao tác `Tự động (Vào / Ra)`, Thời gian `2026-12-27T20:00`, Mã thiết bị để trống; bấm **Ghi nhận**.

**Kỳ vọng:**
- [ ] UI báo đỏ: “Hội viên không có gói tập còn hiệu lực để vào cổng.”
- [ ] API trả `ok=false`, `number=50305`; không có dòng `CheckIn` mới của HV8 ngày 27/12.

```sql
SELECT COUNT(*) AS SoDong_HV8_2712
FROM dbo.CheckIn
WHERE MaHV = 8 AND ThoiGianVao >= '2026-12-27' AND ThoiGianVao < '2026-12-28';
-- Kỳ vọng: 0 (hoặc bằng baseline trước test)
```

**Kết quả:** PASS [ ] · FAIL [ ]

#### M3-06 (P1) — Từ chối thiết bị không thuộc chi nhánh (KB-05)

**Thao tác:** HV `1`, CN `1`, Thao tác `Tự động (Vào / Ra)`, Thời gian `2026-12-27T20:00`, Mã thiết bị `QR00201` (thiết bị của CN2); bấm **Ghi nhận**.

**Kỳ vọng:**
- [ ] UI báo đỏ: “Thiết bị không tồn tại hoặc không thuộc chi nhánh này.”
- [ ] API trả `number=50309`; không ghi `CheckIn` mới.

**Kết quả:** PASS [ ] · FAIL [ ]

#### M3-07 (P1) — Từ chối check-in khi đang có lượt mở ở chi nhánh khác (KB-05)

**Thao tác:** HV `25`, CN `1`, Thao tác `Tự động (Vào / Ra)`, **để trống Thời gian** (hệ thống dùng giờ hiện tại), Mã thiết bị để trống; bấm **Ghi nhận**.

**Kỳ vọng:**
- [ ] UI báo đỏ: “KB-05: Hội viên đang có lượt check-in mở ở chi nhánh khác, vui lòng liên hệ lễ tân.”
- [ ] API trả `number=50308`.
- [ ] SQL: lượt mở của HV25 tại CN11 vẫn còn `ThoiGianRa IS NULL`; không phát sinh dòng mới ở CN1 cho HV25.

> Ghi chú: với `AUTO`, chỉ khi lượt đang mở đã quá 60 giây mới bị chặn `50308`; nếu quét trong vòng 60 giây, hệ thống trả `IGNORED` theo quy tắc chống quét lặp. Dữ liệu mẫu HV25 đã mở từ 27/11 nên thỏa điều kiện.

**Kết quả:** PASS [ ] · FAIL [ ]

---

### Nhóm B — DM-06: Đặt lịch PT & chống trùng lịch (KB-06, KT-05)

#### M3-08 (P0) — Đặt lịch PT hợp lệ (lịch A)

**Thao tác:** Chuyển sang thẻ **Đặt lịch huấn luyện**, nhập:

| Trường | Giá trị |
| --- | --- |
| Mã gói đã mua (PT 1-1) | `78352` |
| Mã HLV | `13` |
| Mã chi nhánh | `1` |
| Thời gian bắt đầu | `2026-12-28T18:00` |
| Thời lượng (phút) | `60` |

Bấm **Đặt lịch PT**.

**Kỳ vọng:**
- [ ] UI báo xanh: “Đã đặt lịch PT #<MaLichHen> thành công.”
- [ ] Bảng lịch hẹn PT có lịch mới: Mã gói ĐM `78352`, Hội viên `Hoàng Thị Giang`, HLV `NV 013`, Chi nhánh `Chi nhánh 01`, Bắt đầu **`2026-12-28 18:00:00`**, Kết thúc **`2026-12-28 19:00:00`**, Trạng thái `Đã đặt`.
- [ ] Ghi lại `MaLichHen` của lịch A.
- [ ] **Kiểm tra múi giờ:** UI và DB đều là 18:00 (không bị lệch thành 11:00 / 01:00 / 25:00).
- [ ] SQL xác nhận:

```sql
SELECT lh.MaLichHen, lh.MaHV, lh.MaGoiDM, lh.MaHLV, lh.MaCN,
       CONVERT(VARCHAR(19), lh.ThoiGianBatDau, 120) AS BatDau,
       CONVERT(VARCHAR(19), lh.ThoiGianKetThuc, 120) AS KetThuc,
       lh.TrangThai
FROM dbo.LichHenPT AS lh
WHERE lh.MaLichHen = <MaLichHen_A>;
-- Kỳ vọng: BatDau = 2026-12-28 18:00:00, KetThuc = 2026-12-28 19:00:00,
--          MaHLV = 13, MaCN = 1, TrangThai = N'Đã đặt'
```

**Kết quả:** PASS [ ] · FAIL [ ] · `MaLichHen_A`: `______`

#### M3-09 (P0) — Chống overbooking: trùng lịch HLV (KB-06, KT-05)

**Thao tác:** Vẫn form Đặt lịch: Mã gói đã mua `78350`, Mã HLV `13`, Mã CN `1`, Thời gian bắt đầu **`2026-12-28T18:30`** (giao với lịch A 18:00–19:00), Thời lượng `60`; bấm **Đặt lịch PT**.

**Kỳ vọng:**
- [ ] UI báo đỏ: “KT-05: HLV đã có lịch đặt trùng khung giờ này.”
- [ ] API trả `ok=false`, `number=50318`.
- [ ] Không tạo lịch mới; SQL: HLV 13 ngày 28/12 vẫn chỉ có 1 lịch (lịch A).

```sql
SELECT COUNT(*) AS SoLich_HLV13_2812
FROM dbo.LichHenPT
WHERE MaHLV = 13 AND TrangThai = N'Đã đặt'
  AND ThoiGianBatDau >= '2026-12-28' AND ThoiGianBatDau < '2026-12-29';
-- Kỳ vọng: 1
```

**Kết quả:** PASS [ ] · FAIL [ ]

#### M3-10 (P1) — Từ chối HLV không công tác tại chi nhánh (RB-21)

**Thao tác:** Mã gói đã mua `78352`, Mã HLV `13`, **Mã chi nhánh `2`**, Thời gian bắt đầu `2026-12-28T20:00`, Thời lượng `60`; bấm **Đặt lịch PT**.

**Kỳ vọng:**
- [ ] UI báo đỏ: “RB-21: HLV không công tác tại chi nhánh này vào ngày đặt lịch.”
- [ ] API trả `number=50313`; không tạo lịch mới.

**Kết quả:** PASS [ ] · FAIL [ ]

---

### Nhóm C — DM-07: Đổi / hủy lịch PT (KB-07, KT-05)

#### M3-11 (P0) — Đổi lịch A sang giờ mới

**Thao tác:** Chuyển thẻ **Đổi hoặc hủy lịch**, nhập:

| Trường | Giá trị |
| --- | --- |
| Mã lịch hẹn | `<MaLichHen_A>` |
| Hành động | `Đổi lịch` |
| Thời gian mới | `2026-12-28T19:30` |
| Mã HLV mới | để trống |
| Mã chi nhánh mới | để trống |
| Thời lượng mới (phút) | `60` |

Bấm **Cập nhật lịch**.

**Kỳ vọng:**
- [ ] UI báo xanh: “Đã đổi lịch hẹn PT #<MaLichHen_A> thành công.”
- [ ] Bảng lịch hẹn: cùng `MaLichHen_A`, Bắt đầu `2026-12-28 19:30:00`, Kết thúc `2026-12-28 20:30:00`, HLV 13, CN1, Trạng thái `Đã đặt`.
- [ ] SQL xác nhận đúng giờ và cùng mã lịch (không sinh lịch mới).

**Kết quả:** PASS [ ] · FAIL [ ]

#### M3-12 (P1) — Đổi lịch thiếu thời gian mới

**Thao tác:** Mã lịch hẹn `<MaLichHen_A>`, Hành động `Đổi lịch`, để trống **Thời gian mới**, các trường khác giữ mặc định; bấm **Cập nhật lịch**.

**Kỳ vọng:**
- [ ] UI báo đỏ: “Khi đổi lịch cần cung cấp ThoiGianBatDauMoi.”
- [ ] API trả `number=50323`; lịch A giữ nguyên 19:30–20:30, trạng thái `Đã đặt`.

**Kết quả:** PASS [ ] · FAIL [ ]

#### M3-13 (P0) — Tạo lịch B rồi hủy lịch B

**Thao tác 1 — tạo lịch B:** Quay lại thẻ **Đặt lịch huấn luyện**: Mã gói đã mua `78350`, Mã HLV `13`, Mã CN `1`, Thời gian bắt đầu `2026-12-28T21:00`, Thời lượng `60`; bấm **Đặt lịch PT**.

**Kỳ vọng 1:**
- [ ] Thành công, ghi lại `MaLichHen_B`; bảng có lịch mới 21:00–22:00, trạng thái `Đã đặt`.

**Thao tác 2 — hủy lịch B:** Thẻ **Đổi hoặc hủy lịch**: Mã lịch hẹn `<MaLichHen_B>`, Hành động **`Hủy lịch`**, các trường thời gian mới để trống; bấm **Cập nhật lịch**.

**Kỳ vọng 2:**
- [ ] UI báo xanh: “Đã hủy lịch hẹn PT #<MaLichHen_B>.”
- [ ] SQL: lịch B có `TrangThai = N'Hủy'`; lịch A vẫn `Đã đặt`.

```sql
SELECT MaLichHen, MaHLV, MaCN,
       CONVERT(VARCHAR(19), ThoiGianBatDau, 120) AS BatDau,
       CONVERT(VARCHAR(19), ThoiGianKetThuc, 120) AS KetThuc,
       TrangThai
FROM dbo.LichHenPT
WHERE MaLichHen IN (<MaLichHen_A>, <MaLichHen_B>);
```

**Kết quả:** PASS [ ] · FAIL [ ] · `MaLichHen_B`: `______`

---

### Nhóm D — DM-08: Hoàn thành & đánh giá buổi PT (KB-07, KT-05)

#### M3-14 (P0) — Hoàn thành lịch A và đánh giá lần 1

**Thao tác:** Chuyển thẻ **Hoàn thành & đánh giá**:

| Trường | Giá trị |
| --- | --- |
| Mã lịch hẹn | `<MaLichHen_A>` |
| Điểm đánh giá (1–5) | `5` |
| Nhận xét | `Buổi tập hiệu quả` |

Bấm **Hoàn thành & Đánh giá**.

**Kỳ vọng:**
- [ ] UI báo xanh: “Đã xác nhận hoàn thành buổi tập #<MaLichHen_A>.”
- [ ] Bảng lịch hẹn: lịch A `TrangThai = Đã hoàn thành`, cột Điểm = `5`, Nhận xét = `Buổi tập hiệu quả`.
- [ ] SQL: đúng 1 dòng `DanhGiaHLV` cho lịch A.

```sql
SELECT MaLichHen, TrangThai FROM dbo.LichHenPT WHERE MaLichHen = <MaLichHen_A>;
SELECT MaDG, MaLichHen, DiemDanhGia, NhanXet,
       CONVERT(VARCHAR(19), NgayDG, 120) AS NgayDG
FROM dbo.DanhGiaHLV WHERE MaLichHen = <MaLichHen_A>;
-- Kỳ vọng: 1 dòng, DiemDanhGia = 5
```

**Kết quả:** PASS [ ] · FAIL [ ]

#### M3-15 (P1) — Các ca lỗi hoàn thành / đánh giá

Thực hiện lần lượt và ghi nhận:

| Ca | Thao tác | Kỳ vọng |
| --- | --- | --- |
| M3-15a | Lặp lại form Hoàn thành & đánh giá với lịch A, điểm `4`, nhận xét `Đánh giá lần 2` | UI báo “RB-79: Lịch hẹn này đã được đánh giá trước đó.”; API `number=50332`; `DanhGiaHLV` của A vẫn **1 dòng** |
| M3-15b | Chọn lịch **B** (đã hủy), điểm `5`; bấm **Hoàn thành & Đánh giá** | UI báo “Không thể hoàn thành hoặc đánh giá lịch hẹn đã hủy.”; API `50331`; B vẫn `Hủy`, không có `DanhGiaHLV` |
| M3-15c | Gọi API với điểm `6` (ô UI có `max=5` nên test bằng curl): `{"maLichHen":<A>,"diemDanhGia":6,"nhanXet":"Test"}` | API trả `number=50330`, thông báo “Điểm đánh giá phải từ 1 đến 5.” |
| M3-15d | Ở tab Đổi hoặc hủy lịch, chọn lịch A (đã hoàn thành), Hành động `Hủy lịch` (hoặc đổi) | UI báo “Chỉ được hủy hoặc đổi lịch đang ở trạng thái Đã đặt.”; API `50322`; trạng thái A vẫn `Đã hoàn thành` |

Ví dụ curl cho M3-15c:

```bash
curl -s -X POST http://localhost:3000/api/m3/hoan-thanh-danh-gia-pt \
  -H 'Content-Type: application/json' \
  -d '{"maLichHen": <MaLichHen_A>, "diemDanhGia": 6, "nhanXet": "Test"}'
```

**Kết quả:** a [ ] b [ ] c [ ] d [ ]

---

## 3. Điểm tích hợp với M4 (Thảo) — kiểm chứng chéo

Chỉ chạy sau khi đã làm xong phần M4 tương ứng (xem `docs/kich_ban_test_Thao_M4.md`), ghi vào biên bản chung.

### INT-01 (P0) — Mua gói ở M4 → được check-in ngay ở M3

1. Ở M4-03 (Thảo), khách mới mua gói `MaGoi=1`, nhận `MaHV_MOI` và `GoiDaMua` đang “Còn hiệu lực”.
2. Kiểm tra SQL:

```sql
SELECT dbo.fn_CoGoiHieuLuc(<MaHV_MOI>, '2026-12-27') AS CoGoi;
-- Kỳ vọng: 1
```

3. Tại **Ghi nhận vào / ra** (M3): `MaHV = <MaHV_MOI>`, CN `1`, thao tác `Tự động (Vào / Ra)`, thời gian `2026-12-27T21:00`, thiết bị để trống → bấm **Ghi nhận**.
   - Kỳ vọng: “Check-in thành công cho hội viên #<MaHV_MOI> tại chi nhánh #1 (thiết bị QR00101).”
4. Check-out: cùng HV, CN1, thao tác `Check-out (Ra)`, thời gian `2026-12-27T21:30`.
   - Kỳ vọng: “Check-out thành công cho hội viên #<MaHV_MOI> (lượt #<MaCheckIn>).”; SQL: `ThoiGianVao=2026-12-27 21:00:00`, `ThoiGianRa=2026-12-27 21:30:00`, `MaCN=1`.

**Kết quả:** PASS [ ] · FAIL [ ]

### INT-02 (P0) — Check-in ở M3 → DM-15 (Thảo) tăng đúng khung giờ

Trước khi chạy M3-02, chụp nhanh lượt lấp đầy CN1 ngày 27/12 (hoặc ngay trước khi check-in HV1):

```sql
SELECT MaCN, Gio, SoHoiVien
FROM dbo.fn_LapDayTheoGio('2026-12-27', '2026-12-27')
WHERE MaCN = 1 AND Gio IN (20, 21)
ORDER BY Gio;
```

Sau khi hoàn tất M3-02 → M3-04 (HV1 check-in 20:00, check-out 20:30): chạy lại câu SQL trên và mở DM-15 kỳ `2026-12-27..2026-12-27`, CN1.

**Kỳ vọng:**
- [ ] Giờ 20 tăng đúng **+1** so với trước test (tham chiếu ban đầu 60, nay 61 nếu chưa có thay đổi khác); tỷ lệ tăng `+0,5` điểm % (do `SucChua=200`, 1 ngày).
- [ ] Không tăng ở giờ 21 (vì đã check-out lúc 20:30, chỉ tính mặt trong giờ 20).
- [ ] INT-01 (nếu chạy) làm giờ 21 tăng thêm +1 → 64 (32,0%) với tham chiếu ban đầu 63 → 64.
- [ ] DM-14 doanh thu **không đổi** sau các thao tác check-in.

**Kết quả:** PASS [ ] · FAIL [ ]

---

## 4. Kiểm chứng KT-01 & KT-05 bằng script SQL

**Lưu ý:** script `40_test_checkin_partition.sql` tạm gỡ/tạo lại một số index để đo baseline và tạo fixture mã âm. Chỉ chạy khi không có người dùng chung DB, tốt nhất **trước khi chụp baseline UI** hoặc sau khi test xong.

```bash
docker exec -i fitlife-mssql2022 /opt/mssql-tools18/bin/sqlcmd \
  -S localhost -U sa -P 'Demo@2026' -C -d FitLifeHub \
  -i /tmp/40_test_checkin_partition.sql
```

Nếu file chưa ở trong container, copy vào trước hoặc chạy PowerShell/redirect tương ứng; cách nhanh:

```bash
docker cp scripts/04_tests/40_test_checkin_partition.sql fitlife-mssql2022:/tmp/
docker exec -i fitlife-mssql2022 /opt/mssql-tools18/bin/sqlcmd \
  -S localhost -U sa -P 'Demo@2026' -C -d FitLifeHub -i /tmp/40_test_checkin_partition.sql
```

**Kỳ vọng:**
- [ ] T1 PASS: `dbo.CheckIn` gắn Partition Scheme theo tháng.
- [ ] T2 PASS: benchmark KT-01 chạy xong; ghi lại logical reads/elapsed Baseline vs Optim.
- [ ] T3 PASS: check-in / quét lặp IGNORED / chặn khác chi nhánh 50308 / check-out.
- [ ] T4 PASS: đặt lịch, chống overbooking `50318`, đổi lịch, hoàn thành & `DanhGiaHLV`, chặn đánh giá lần 2 `50332`.
- [ ] Dòng tổng kết cuối: `KET QUA M3: PASS=4, FAIL=0`.
- [ ] Sau khi chạy, kiểm tra index/partition còn nguyên:

```sql
SELECT name, is_unique, filter_definition
FROM sys.indexes
WHERE object_id = OBJECT_ID('dbo.CheckIn')
  AND name = 'IX_Filtered_CheckIn_MaHV_DangMo';

SELECT COUNT(*) AS SoPartition
FROM sys.partitions
WHERE object_id = OBJECT_ID('dbo.CheckIn') AND index_id IN (0, 1);
-- Kỳ vọng: > 1 (nhiều phân vùng tháng)
```

> Nếu muốn test nhanh trước khi benchmark, có thể chạy riêng phần T1/T3/T4 sau khi áp dụng script; không bỏ qua việc lưu output để làm minh chứng KT-01/KT-05.

---

## 5. Tiêu chí PASS và biên bản

### 5.1. Checklist tổng hợp

| Mã | Nội dung ngắn | Ưu tiên | Kết quả | Bằng chứng |
| --- | --- | --- | --- | --- |
| M3-01 | Smoke UI + `/api/m3/_info` | P0 | [ ] PASS [ ] FAIL | |
| M3-02 | Check-in HV1 CN1 QR00101 | P0 | [ ] PASS [ ] FAIL | MaCheckIn: |
| M3-03 | Quét lặp <60s → IGNORED | P0 | [ ] PASS [ ] FAIL | |
| M3-04 | Check-out HV1 20:30 | P0 | [ ] PASS [ ] FAIL | |
| M3-05 | HV8 không gói → 50305 | P0 | [ ] PASS [ ] FAIL | |
| M3-06 | Sai thiết bị → 50309 | P1 | [ ] PASS [ ] FAIL | |
| M3-07 | Lượt mở CN khác → 50308 | P1 | [ ] PASS [ ] FAIL | |
| M3-08 | Đặt lịch A 28/12 18:00 | P0 | [ ] PASS [ ] FAIL | MaLichHen_A: |
| M3-09 | Overbooking → 50318 | P0 | [ ] PASS [ ] FAIL | |
| M3-10 | HLV sai CN → 50313 | P1 | [ ] PASS [ ] FAIL | |
| M3-11 | Đổi lịch A → 19:30 | P0 | [ ] PASS [ ] FAIL | |
| M3-12 | Đổi thiếu giờ → 50323 | P1 | [ ] PASS [ ] FAIL | |
| M3-13 | Tạo B + Hủy B | P0 | [ ] PASS [ ] FAIL | MaLichHen_B: |
| M3-14 | Hoàn thành + đánh giá A = 5 | P0 | [ ] PASS [ ] FAIL | MaDG: |
| M3-15 | Lỗi 50332/50331/50330/50322 | P1 | [ ] PASS [ ] FAIL | |
| INT-01 | M4 mua gói → M3 check-in được | P0 | [ ] PASS [ ] FAIL | MaHV: |
| INT-02 | M3 check-in → DM-15 tăng đúng giờ | P0 | [ ] PASS [ ] FAIL | |
| SQL | `40_test_checkin_partition.sql` PASS 4/0 | P0 | [ ] PASS [ ] FAIL | |

### 5.2. Điều kiện kết luận

- [ ] Toàn bộ ca **P0** PASS, không còn FAIL chưa xử lý.
- [ ] UI hiển thị đúng thông điệp, thời gian lưu/đọc đúng giờ Việt Nam (18:00 không lệch múi giờ).
- [ ] Các ca lỗi không để lại dữ liệu rác (không tạo check-in/lịch hẹn/đánh giá ngoài mong đợi).
- [ ] Có đủ bằng chứng KT-01/KT-05: output script PASS 4/0 và số đo logical reads/elapsed baseline → tối ưu.
- [ ] Có kết quả kiểm chứng chéo với Thảo (INT-01/INT-02) ghi trong biên bản chung.

**Ghi chú sự cố / người xử lý:**

| Mã ca | Hiện tượng | Nguyên nhân nghi ngờ | Người xử lý | Trạng thái |
| --- | --- | --- | --- | --- |
| | | | | |
