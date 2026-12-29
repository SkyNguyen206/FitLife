# FitLife Hub Web

Ứng dụng web quản lý phòng gym (vanilla HTML/CSS/JS + Express + `mssql`), kết nối SQL Server.

## Chạy

```bash
cd app
npm install
cp .env.example .env
# sửa DB_PASSWORD trong .env
npm start
```

Mở: http://localhost:3000

## Cấu hình

Xem `.env.example`. Không commit mật khẩu thật.

- `BOOKING_TABLE=LichHenPT` (mặc định và duy nhất được whitelist). Bảng `LichHenPT_V5Bench` là bảng mô phỏng cũ, đã bỏ khỏi schema/deploy hiện tại.

## Chức năng

- Trang chủ: các tab quản lý nghiệp vụ M1 (tra cứu công tác, điều chuyển nhân viên, mức hoa hồng, hoa hồng theo kỳ, đối soát KT-06) cùng các API membership đã cài ở `/api/m1` (`dang-ky-hoi-vien`, `tao-goi-da-mua`, `ghi-diem`, `co-goi-hieu-luc`, `ty-le-giam`, `tien-ich`, `so-buoi-con-lai`, job hết hạn).
- Header thực thể: xem danh sách dữ liệu các bảng chính (Hội viên, Gói dịch vụ, Hóa đơn, Chi nhánh, Nhân viên, Lịch công tác, Hoa hồng PT, Kỳ hoa hồng).
- API gọi thủ tục/hàm SQL Server M1: `fn_XacDinhChiNhanhTaiNgay`, `sp_DieuChuyenNhanVien`, `sp_TinhHoaHongPT`, `sp_ChotKyHoaHong`; trigger `TRG_MucHoaHongPT_AppendOnly`, `TRG_KyHoaHong_KhoaKyChot`, `TRG_KyHoaHong_ChanMoKhoa`, `TRG_LichSuCongTac_KhoangCongTac` kiểm soát dữ liệu.
- Router `/api/m2`: hội viên & loyalty (`/api/m2/kiem-tra-quyen-vao-cong`, `/api/m2/lich-su-hang`, `/api/m2/lich-su-diem`). Đăng ký hội viên/mua gói đầu tiên và cộng điểm/xét hạng nằm trong `/api/m4/lap-hoa-don` (`usp_ThanhToan_HoaDon`); hạ hạng do job `usp_Job_HetHanDiem` (00:10).
- Router `/api/m3`: check-in & lịch PT (`/api/m3/check-in-out`, `/api/m3/dat-lich-pt`, `/api/m3/huy-doi-lich-pt`, `/api/m3/hoan-thanh-danh-gia-pt`, …).
- Router `/api/m4`: hóa đơn & báo cáo (`/api/m4/danh-muc`, `/api/m4/lap-hoa-don`, `/api/m4/bao-cao-doanh-thu`, `/api/m4/bao-cao-ty-le-lap-day`, `/api/m4/doi-soat-doanh-thu`).
- `/api/m4/public-catalog` chỉ trả gói dịch vụ và chi nhánh đang hoạt động cho trang giới thiệu.
- `POST /api/member-portal/lookup` nối cổng hội viên nội bộ với gói đã mua, lịch PT, điểm/hạng, hóa đơn và hồ sơ theo `MaHV`. Đây là demo không đăng nhập; ai biết mã hội viên có thể xem dữ liệu, nên không triển khai route này trên môi trường công khai. Response không chứa CCCD và gửi `Cache-Control: no-store`.
- Mỗi router có `/api/mX/_info` mô tả phạm vi và đối tượng CSDL đang dùng.

Backend: `server.js`, `db.js`, `routes/`. Frontend: `public/`.
