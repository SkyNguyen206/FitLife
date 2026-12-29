FitLife Hub - bộ dữ liệu 18 tháng (01/07/2025 - 29/12/2026)

1. Reset DB, deploy schema + function + procedure + trigger + index.
   KHÔNG chạy các seed 01-07 cũ (bộ này thay toàn bộ).
2. python generate.py                      -> out/  (~55 giây, khoảng 5,5 triệu check-in)
   python generate.py --scale 0.05 --out small      -> bản nhỏ để test chức năng
3. python verify.py out 2026-12-29T18:30:00         -> phải PASS
4. pip install pyodbc; đặt biến MSSQL_PWD; python load.py out
   (load.py tự nạp CSV, chốt các kỳ hoa hồng cũ và chạy usp_TongHop_DoanhThu + usp_Job_TongHopLapDay)

Đổi mốc "hiện tại": --as-of 2027-01-05T18:30:00 (dùng cùng mốc cho verify.py).
Trạng thái gói và điểm tính theo mốc này, nên sinh sát ngày demo.

Giản lược (ghi vào báo cáo):
- TonKho là số tồn tại mốc hiện tại, không mô phỏng nhập hàng.
- Giá gói và giá sản phẩm không đổi trong 18 tháng.
- Toàn bộ hành vi (tỷ lệ gia hạn, giờ cao điểm, chi nhánh đông/vắng) là giả định.
- LichSuDiem khoảng 220k dòng, cao hơn ước lượng 135k ở T4: cập nhật T4.
- Check-in đầu kỳ thưa hơn vì hội viên đăng ký dần.
