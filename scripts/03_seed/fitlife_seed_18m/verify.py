#!/usr/bin/env python3
"""Kiểm tra độc lập bộ CSV: nạp vào SQLite với PK/UNIQUE/CHECK/FK theo T2, rồi đếm vi phạm RB.
    python verify.py out 2026-12-29T18:30:00
"""
import calendar, csv, os, sqlite3, sys
from datetime import date
out, NOW = sys.argv[1], sys.argv[2].replace("T", " ")
TODAY = NOW[:10]
t_d = date.fromisoformat(TODAY)
y, mo = divmod(t_d.month - 13, 12)
CUT = date(t_d.year + y, mo + 1, min(t_d.day, calendar.monthrange(t_d.year + y, mo + 1)[1])).isoformat()
db = sqlite3.connect(os.path.join(out, "_verify.db"))
db.executescript("PRAGMA journal_mode=OFF; PRAGMA synchronous=OFF; PRAGMA foreign_keys=OFF;")
DDL = {
 "ChiNhanh": "PRIMARY KEY(MaCN), CHECK(GioMo<GioDong), CHECK(SucChua>0), CHECK(TrangThai IN ('Đang hoạt động','Ngừng hoạt động'))",
 "TienIch": "PRIMARY KEY(MaTI), UNIQUE(TenTI)",
 "ChiNhanh_TienIch": "PRIMARY KEY(MaCN,MaTI), FOREIGN KEY(MaCN) REFERENCES ChiNhanh, FOREIGN KEY(MaTI) REFERENCES TienIch",
 "NhanVien": "PRIMARY KEY(MaNV), CHECK(LuongCoBan>0), CHECK(TrangThai IN ('Đang làm','Đã nghỉ')), CHECK(ChucVu IN ('HLV','Lễ tân','Quản lý chi nhánh','Nhân viên bán hàng'))",
 "HLV": "PRIMARY KEY(MaNV), FOREIGN KEY(MaNV) REFERENCES NhanVien",
 "LeTan": "PRIMARY KEY(MaNV), FOREIGN KEY(MaNV) REFERENCES NhanVien",
 "NhanVienBanHang": "PRIMARY KEY(MaNV), FOREIGN KEY(MaNV) REFERENCES NhanVien",
 "QuanLyChiNhanh": "PRIMARY KEY(MaNV), UNIQUE(MaCN), FOREIGN KEY(MaNV) REFERENCES NhanVien, FOREIGN KEY(MaCN) REFERENCES ChiNhanh",
 "LichSuCongTac": "PRIMARY KEY(MaNV,NgayBatDau), CHECK(NgayKetThuc IS NULL OR NgayKetThuc>=NgayBatDau), FOREIGN KEY(MaNV) REFERENCES NhanVien, FOREIGN KEY(MaCN) REFERENCES ChiNhanh",
 "MucHoaHongPT": "PRIMARY KEY(NgayApDung), CHECK(SoTien>0)",
 "KyHoaHong": "PRIMARY KEY(Thang,Nam), CHECK(Thang BETWEEN 1 AND 12), CHECK(TrangThai IN ('Chưa chốt','Đã chốt')), FOREIGN KEY(NgayApDung) REFERENCES MucHoaHongPT",
 "HangThanhVien": "PRIMARY KEY(MaHang), UNIQUE(TenHang), UNIQUE(DiemToiThieu), CHECK(DiemToiThieu>=0), CHECK(CAST(TyLeGiamGia AS REAL)>=0 AND CAST(TyLeGiamGia AS REAL)<1)",
 "GoiDichVu": "PRIMARY KEY(MaGoi), UNIQUE(TenGoi), CHECK(LoaiGoi IN ('Gym','Yoga','PT 1-1','Spa')), CHECK(ThoiHan IN (3,6,12)), CHECK(GiaBan>0), CHECK((LoaiGoi='PT 1-1' AND SoBuoiPT IS NOT NULL AND SoBuoiPT>0) OR (LoaiGoi<>'PT 1-1' AND SoBuoiPT IS NULL))",
 "SanPham": "PRIMARY KEY(MaSP), CHECK(GiaBan>0)",
 "TonKho": "PRIMARY KEY(MaSP,MaCN), CHECK(SoLuongTon>=0), FOREIGN KEY(MaSP) REFERENCES SanPham, FOREIGN KEY(MaCN) REFERENCES ChiNhanh",
 "ThietBi": "PRIMARY KEY(MaThietBi), UNIQUE(MaThietBi,MaCN), UNIQUE(MaCN,TenThietBi), CHECK(TrangThai IN ('Hoạt động','Bảo trì','Ngừng hoạt động')), FOREIGN KEY(MaCN) REFERENCES ChiNhanh",
 "HoiVien": f"PRIMARY KEY(MaHV), UNIQUE(CCCD), UNIQUE(SDTHV), CHECK(length(trim(HoTenHV))>0), CHECK(GioiTinh IN ('Nam','Nữ','Khác')), CHECK(NgaySinh<='{TODAY}'), CHECK(NgayDangKy>=NgaySinh), CHECK(DiemTichLuy>=0), CHECK(length(CCCD)=12 AND CCCD NOT GLOB '*[^0-9]*'), CHECK(length(SDTHV)=10 AND SDTHV NOT GLOB '*[^0-9]*' AND substr(SDTHV,1,1)='0'), CHECK(Email IS NULL OR Email LIKE '%_@_%._%')",
 "HoaDon": "PRIMARY KEY(MaHD), CHECK(GiamGia>=0), CHECK(MaHV IS NOT NULL OR GiamGia=0), CHECK(HinhThucThanhToan IN ('Tiền mặt','VNPay','Thẻ')), FOREIGN KEY(MaNVLap) REFERENCES NhanVien, FOREIGN KEY(MaHV) REFERENCES HoiVien, FOREIGN KEY(MaCN) REFERENCES ChiNhanh",
 "ChiTietHoaDon": "PRIMARY KEY(MaHD,STT), CHECK(DonGia>=0), CHECK(SoLuong>0), FOREIGN KEY(MaHD) REFERENCES HoaDon",
 "ChiTietHoaDonSP": "PRIMARY KEY(MaHD,STT), FOREIGN KEY(MaHD,STT) REFERENCES ChiTietHoaDon, FOREIGN KEY(MaSP) REFERENCES SanPham",
 "ChiTietHoaDonGoi": "PRIMARY KEY(MaHD,STT), FOREIGN KEY(MaHD,STT) REFERENCES ChiTietHoaDon, FOREIGN KEY(MaGoi) REFERENCES GoiDichVu",
 "GoiDaMua": "PRIMARY KEY(MaGoiDM), UNIQUE(MaHD,STT), UNIQUE(MaGoiDM,MaHV), CHECK(TrangThai IN ('Còn hiệu lực','Hết hạn')), CHECK(NgayHetHan>NgayBatDau), FOREIGN KEY(MaHV) REFERENCES HoiVien, FOREIGN KEY(MaGoi) REFERENCES GoiDichVu, FOREIGN KEY(MaHD,STT) REFERENCES ChiTietHoaDonGoi",
 "LichSuDiem": "PRIMARY KEY(MaHD), CHECK(SoDiem>0), CHECK(TrangThaiXet IN ('Còn hạn','Hết hạn')), FOREIGN KEY(MaHD) REFERENCES HoaDon, FOREIGN KEY(MaHV) REFERENCES HoiVien",
 "LichSuHang": "PRIMARY KEY(MaHV,ThoiDiemHieuLuc), FOREIGN KEY(MaHV) REFERENCES HoiVien, FOREIGN KEY(MaHang) REFERENCES HangThanhVien",
 "CheckIn": "CHECK(ThoiGianRa IS NULL OR ThoiGianRa>ThoiGianVao), FOREIGN KEY(MaThietBi,MaCN) REFERENCES ThietBi(MaThietBi,MaCN), FOREIGN KEY(MaHV) REFERENCES HoiVien",
 "LichHenPT": "PRIMARY KEY(MaLichHen), CHECK(TrangThai IN ('Đã đặt','Đã hoàn thành','Hủy')), CHECK(ThoiGianKetThuc IS NULL OR ThoiGianKetThuc>ThoiGianBatDau), FOREIGN KEY(MaHV) REFERENCES HoiVien, FOREIGN KEY(MaGoiDM,MaHV) REFERENCES GoiDaMua(MaGoiDM,MaHV), FOREIGN KEY(MaHLV) REFERENCES HLV(MaNV), FOREIGN KEY(MaCN) REFERENCES ChiNhanh",
 "DanhGiaHLV": "UNIQUE(MaLichHen), CHECK(DiemDanhGia BETWEEN 1 AND 5), FOREIGN KEY(MaLichHen) REFERENCES LichHenPT",
 "HoaHongPT": "PRIMARY KEY(MaNV,MaCN,Thang,Nam), CHECK(SoBuoi>0), FOREIGN KEY(MaNV) REFERENCES HLV, FOREIGN KEY(MaCN) REFERENCES ChiNhanh, FOREIGN KEY(Thang,Nam) REFERENCES KyHoaHong(Thang,Nam)",
}
INT = {"MaCN","MaTI","MaNV","MaHang","MaGoi","MaSP","MaHV","MaHD","STT","MaGoiDM","MaLichHen",
       "MaHLV","MaNVLap","SucChua","LuongCoBan","SoTien","Thang","Nam","SoBuoi","DiemToiThieu","ThoiHan",
       "SoBuoiPT","GiaBan","SoLuongTon","DiemTichLuy","GiamGia","DonGia","SoLuong","SoDiem","DiemDanhGia"}
for t, cons in DDL.items():
    with open(os.path.join(out, t + ".csv"), encoding="utf-8", newline="") as f:
        r = csv.reader(f); cols = next(r)
        db.execute(f"DROP TABLE IF EXISTS {t}")
        db.execute(f"CREATE TABLE {t}(" + ",".join(f"{c} {'INTEGER' if c in INT else 'TEXT'}" for c in cols) + f",{cons})")
        db.executemany(f"INSERT INTO {t} VALUES({','.join('?'*len(cols))})",
                       ([None if v == "" else (v.replace("T", " ") if len(v) == 19 and v[10:11] == "T" else v) for v in row] for row in r))
    db.commit()
db.executescript("""
CREATE UNIQUE INDEX ux1 ON LichSuCongTac(MaNV) WHERE NgayKetThuc IS NULL;
CREATE UNIQUE INDEX ux2 ON CheckIn(MaHV) WHERE ThoiGianRa IS NULL;
CREATE UNIQUE INDEX ux3 ON LichHenPT(MaHLV,ThoiGianBatDau) WHERE TrangThai<>'Hủy';
CREATE UNIQUE INDEX ux4 ON LichHenPT(MaHV,ThoiGianBatDau) WHERE TrangThai<>'Hủy';
CREATE INDEX ix1 ON CheckIn(MaHV,ThoiGianVao);
CREATE INDEX ix2 ON GoiDaMua(MaHV,NgayBatDau);
CREATE INDEX ix3 ON LichSuCongTac(MaNV,NgayBatDau);
CREATE INDEX ix4 ON LichSuDiem(MaHV);
""")
fail = 0
def check(name, sql):
    global fail
    n = db.execute(sql).fetchone()[0]
    fail += n != 0
    print(f"{'OK  ' if n == 0 else 'FAIL'} {name}: {n}", flush=True)

n = len(db.execute("PRAGMA foreign_key_check").fetchall()); fail += n != 0
print(f"{'OK  ' if n == 0 else 'FAIL'} khóa ngoại: {n}")
staff_on = "EXISTS(SELECT 1 FROM LichSuCongTac s WHERE s.MaNV={nv} AND s.MaCN={cn} AND {d}>=s.NgayBatDau AND (s.NgayKetThuc IS NULL OR {d}<=s.NgayKetThuc))"
check("RB-13 lịch sử công tác hở/chồng", """SELECT COUNT(*) FROM (SELECT NgayBatDau, LAG(NgayKetThuc) OVER w AS p,
  ROW_NUMBER() OVER w AS r FROM LichSuCongTac WINDOW w AS (PARTITION BY MaNV ORDER BY NgayBatDau))
  WHERE r>1 AND (p IS NULL OR date(p,'+1 day')<>NgayBatDau)""")
check("RB-04 đủ 4 vai trò khớp bảng con", """SELECT COUNT(*) FROM NhanVien n WHERE
  (ChucVu='HLV')<>(MaNV IN (SELECT MaNV FROM HLV))
  OR (ChucVu='Lễ tân')<>(MaNV IN (SELECT MaNV FROM LeTan))
  OR (ChucVu='Nhân viên bán hàng')<>(MaNV IN (SELECT MaNV FROM NhanVienBanHang))
  OR (ChucVu='Quản lý chi nhánh')<>(MaNV IN (SELECT MaNV FROM QuanLyChiNhanh))
  OR EXISTS(SELECT 1 FROM QuanLyChiNhanh q JOIN LichSuCongTac l USING(MaNV) WHERE q.MaNV=n.MaNV AND l.NgayKetThuc IS NULL AND l.MaCN<>q.MaCN)""")
check("RB-03/08/09 trạng thái NV khớp lịch sử mở", """SELECT COUNT(*) FROM NhanVien n WHERE
  (TrangThai='Đang làm' AND (SELECT COUNT(*) FROM LichSuCongTac l WHERE l.MaNV=n.MaNV AND l.NgayKetThuc IS NULL)<>1)
  OR (TrangThai='Đã nghỉ' AND EXISTS(SELECT 1 FROM LichSuCongTac l WHERE l.MaNV=n.MaNV AND l.NgayKetThuc IS NULL))
  OR EXISTS(SELECT 1 FROM LichSuCongTac l JOIN ChiNhanh c USING(MaCN) WHERE l.MaNV=n.MaNV AND l.NgayKetThuc IS NULL AND c.TrangThai<>'Đang hoạt động')""")
check("RB-113 người lập HĐ đúng chi nhánh & chức vụ", "SELECT COUNT(*) FROM HoaDon h JOIN NhanVien n ON n.MaNV=h.MaNVLap WHERE n.ChucVu NOT IN ('Lễ tân','Nhân viên bán hàng') OR NOT " + staff_on.format(nv="h.MaNVLap", cn="h.MaCN", d="h.NgayLap"))
check("RB-70 HLV đúng chi nhánh ngày dạy", "SELECT COUNT(*) FROM LichHenPT l WHERE NOT " + staff_on.format(nv="l.MaHLV", cn="l.MaCN", d="date(l.ThoiGianBatDau)"))
check("RB-100/110 đúng một bản ghi con", """SELECT COUNT(*) FROM ChiTietHoaDon c LEFT JOIN ChiTietHoaDonSP s USING(MaHD,STT)
  LEFT JOIN ChiTietHoaDonGoi g USING(MaHD,STT) WHERE (s.MaSP IS NULL)=(g.MaGoi IS NULL)""")
check("RB-42/43 dòng gói hợp lệ & tiện ích CN", """SELECT COUNT(*) FROM ChiTietHoaDonGoi c JOIN ChiTietHoaDon d USING(MaHD,STT)
  JOIN HoaDon h USING(MaHD) JOIN GoiDichVu g USING(MaGoi) JOIN ChiNhanh cn USING(MaCN) LEFT JOIN GoiDaMua m USING(MaHD,STT)
  WHERE d.SoLuong<>1 OR h.MaHV IS NULL OR m.MaGoiDM IS NULL OR cn.TrangThai<>'Đang hoạt động'
     OR NOT EXISTS(SELECT 1 FROM ChiNhanh_TienIch ct JOIN TienIch ti USING(MaTI) WHERE ct.MaCN=h.MaCN
       AND ti.TenTI=CASE g.LoaiGoi WHEN 'PT 1-1' THEN 'Personal Training' WHEN 'Spa' THEN 'Spa/Sauna' ELSE g.LoaiGoi END)""")
check("RB-39/45 gói khớp hóa đơn", """SELECT COUNT(*) FROM GoiDaMua g JOIN HoaDon h USING(MaHD) JOIN ChiTietHoaDonGoi c USING(MaHD,STT)
  WHERE h.MaHV IS NOT g.MaHV OR c.MaGoi<>g.MaGoi OR h.NgayLap<>g.NgayBatDau""")
check("RB-39 trạng thái theo ngày", f"SELECT COUNT(*) FROM GoiDaMua WHERE TrangThai<>CASE WHEN NgayHetHan<'{TODAY}' THEN 'Hết hạn' ELSE 'Còn hiệu lực' END")
check("RB-36 ngày đăng ký = hóa đơn gói đầu", """SELECT COUNT(*) FROM HoiVien v WHERE v.NgayDangKy IS NOT (SELECT MIN(NgayBatDau) FROM GoiDaMua g WHERE g.MaHV=v.MaHV)""")
db.execute("CREATE TEMP TABLE tong AS SELECT MaHD, SUM(SoLuong*DonGia) T FROM ChiTietHoaDon GROUP BY MaHD")
db.execute("CREATE INDEX temp.it ON tong(MaHD)")
check("RB-41 điểm = floor(T/100000) & hạn điểm", f"""SELECT COUNT(*) FROM HoaDon h JOIN tong t USING(MaHD) LEFT JOIN LichSuDiem d USING(MaHD)
  WHERE (h.MaHV IS NOT NULL AND COALESCE(d.SoDiem,0)<>t.T/100000)
     OR (h.MaHV IS NULL AND d.MaHD IS NOT NULL)
     OR (d.MaHD IS NOT NULL AND (d.MaHV<>h.MaHV OR date(d.ThoiDiem)<>h.NgayLap
         OR d.TrangThaiXet<>CASE WHEN date(d.ThoiDiem)<'{CUT}' THEN 'Hết hạn' ELSE 'Còn hạn' END))""")
check("RB-47 điểm cache = sổ còn hạn", """SELECT COUNT(*) FROM HoiVien v LEFT JOIN (SELECT MaHV,SUM(SoDiem) s FROM LichSuDiem
  WHERE TrangThaiXet='Còn hạn' GROUP BY MaHV) x USING(MaHV) WHERE v.DiemTichLuy<>COALESCE(x.s,0)""")
db.execute("""CREATE TEMP TABLE hang AS SELECT MaHV, MaHang FROM (SELECT MaHV, MaHang,
  ROW_NUMBER() OVER (PARTITION BY MaHV ORDER BY ThoiDiemHieuLuc DESC) r FROM LichSuHang) WHERE r=1""")
check("RB-46 hạng hiện tại khớp điểm", """SELECT COUNT(*) FROM HoiVien v JOIN hang h USING(MaHV)
  WHERE h.MaHang<>CASE WHEN DiemTichLuy>=500 THEN 3 WHEN DiemTichLuy>=200 THEN 2 ELSE 1 END""")
check("LichSuHang không ở tương lai", f"SELECT COUNT(*) FROM LichSuHang WHERE ThoiDiemHieuLuc>'{NOW}'")
check("RB-48 giảm giá theo hạng lúc lập", """SELECT COUNT(*) FROM HoaDon h JOIN tong t USING(MaHD) WHERE h.MaHV IS NOT NULL AND h.GiamGia <> t.T *
  CASE COALESCE((SELECT MaHang FROM LichSuHang l WHERE l.MaHV=h.MaHV AND l.ThoiDiemHieuLuc <
     (SELECT MIN(ThoiGianLap) FROM ChiTietHoaDon c WHERE c.MaHD=h.MaHD)
     ORDER BY l.ThoiDiemHieuLuc DESC LIMIT 1),1) WHEN 3 THEN 10 WHEN 2 THEN 5 ELSE 0 END / 100""")
check("RB-63 check-in có gói hiệu lực & thiết bị hoạt động", """SELECT COUNT(*) FROM CheckIn c JOIN ThietBi tb USING(MaThietBi,MaCN) JOIN ChiNhanh cn USING(MaCN)
  WHERE tb.TrangThai<>'Hoạt động' OR cn.TrangThai<>'Đang hoạt động'
     OR time(c.ThoiGianVao)<cn.GioMo OR time(c.ThoiGianVao)>cn.GioDong
     OR NOT EXISTS(SELECT 1 FROM GoiDaMua g WHERE g.MaHV=c.MaHV AND date(c.ThoiGianVao) BETWEEN g.NgayBatDau AND g.NgayHetHan)""")
check("check-in chồng giờ / tương lai", f"""SELECT COUNT(*) FROM (SELECT ThoiGianVao v, LAG(COALESCE(ThoiGianRa,'9999')) OVER
  (PARTITION BY MaHV ORDER BY ThoiGianVao) p FROM CheckIn) WHERE v<p OR v>'{NOW}'""")
check("RB-67/68 lịch đúng gói PT còn hạn", """SELECT COUNT(*) FROM LichHenPT l JOIN GoiDaMua g USING(MaGoiDM,MaHV) JOIN GoiDichVu d USING(MaGoi)
  WHERE d.LoaiGoi<>'PT 1-1' OR date(l.ThoiGianBatDau) NOT BETWEEN g.NgayBatDau AND g.NgayHetHan""")
check("RB-74 không vượt số buổi", """SELECT COUNT(*) FROM (SELECT l.MaGoiDM FROM LichHenPT l JOIN GoiDaMua g USING(MaGoiDM) JOIN GoiDichVu d USING(MaGoi)
  WHERE l.TrangThai<>'Hủy' GROUP BY l.MaGoiDM HAVING COUNT(*)>MAX(d.SoBuoiPT))""")
check("RB-78 đánh giá lịch đã hoàn thành", f"""SELECT COUNT(*) FROM DanhGiaHLV d JOIN LichHenPT l USING(MaLichHen)
  WHERE l.TrangThai<>'Đã hoàn thành' OR d.NgayDG<l.ThoiGianBatDau OR d.NgayDG>'{NOW}'""")
check("LichHenPT không trùng khoảng giờ & đúng mốc", f"""SELECT COUNT(*) FROM (
  SELECT ThoiGianBatDau s, LAG(COALESCE(ThoiGianKetThuc, datetime(ThoiGianBatDau,'+60 minutes'))) OVER (PARTITION BY MaHLV ORDER BY ThoiGianBatDau) p
  FROM LichHenPT WHERE TrangThai<>'Hủy') WHERE s<p""")
check("RB-21/25/26/28 HoaHongPT & KyHoaHong khớp lịch dạy", f"""WITH calc AS (
  SELECT l.MaHLV MaNV, s.MaCN, CAST(strftime('%m',l.ThoiGianBatDau) AS INTEGER) Thang,
         CAST(strftime('%Y',l.ThoiGianBatDau) AS INTEGER) Nam, COUNT(*) SoBuoi
  FROM LichHenPT l JOIN LichSuCongTac s ON s.MaNV=l.MaHLV
   AND date(l.ThoiGianBatDau)>=s.NgayBatDau AND (s.NgayKetThuc IS NULL OR date(l.ThoiGianBatDau)<=s.NgayKetThuc)
  WHERE l.TrangThai='Đã hoàn thành' AND strftime('%Y-%m',l.ThoiGianBatDau)<'{TODAY[:7]}'
  GROUP BY l.MaHLV, s.MaCN, Thang, Nam)
  SELECT (SELECT COUNT(*) FROM calc c LEFT JOIN HoaHongPT h USING(MaNV,MaCN,Thang,Nam) WHERE COALESCE(h.SoBuoi,-1)<>c.SoBuoi)
       + (SELECT COUNT(*) FROM HoaHongPT h LEFT JOIN calc c USING(MaNV,MaCN,Thang,Nam) WHERE c.SoBuoi IS NULL)
       + (SELECT COUNT(*) FROM KyHoaHong k WHERE k.NgayApDung<>(SELECT MAX(m.NgayApDung) FROM MucHoaHongPT m
           WHERE m.NgayApDung<=printf('%04d-%02d-01',k.Nam,k.Thang)))""")

print("\n== Kịch bản có dữ liệu (phải > 0) ==")
for name, sql in {
 "gói hết hạn trong 7 ngày": f"SELECT COUNT(*) FROM GoiDaMua WHERE NgayHetHan BETWEEN '{TODAY}' AND date('{TODAY}','+7 day')",
 "hội viên >30 ngày chưa quay lại": f"SELECT COUNT(*) FROM (SELECT MaHV FROM CheckIn GROUP BY MaHV HAVING MAX(ThoiGianVao)<date('{TODAY}','-30 day'))",
 "lượt đang mở": "SELECT COUNT(*) FROM CheckIn WHERE ThoiGianRa IS NULL",
 "lịch đã đặt tương lai": f"SELECT COUNT(*) FROM LichHenPT WHERE TrangThai='Đã đặt' AND ThoiGianBatDau>'{NOW}'",
 "HLV 1 dạy 2 chi nhánh tháng 6/2026": "SELECT COUNT(*)-1 FROM HoaHongPT WHERE MaNV=1 AND Thang=6 AND Nam=2026",
 "hội viên Gold": "SELECT COUNT(*) FROM hang WHERE MaHang=2",
 "hội viên Platinum": "SELECT COUNT(*) FROM hang WHERE MaHang=3",
 "hạ hạng": "SELECT COUNT(*) FROM (SELECT MaHang, LAG(MaHang) OVER (PARTITION BY MaHV ORDER BY ThoiDiemHieuLuc) p FROM LichSuHang) WHERE MaHang<p",
 "điểm hết hạn": "SELECT COUNT(*) FROM LichSuDiem WHERE TrangThaiXet='Hết hạn'",
 "hóa đơn khách vãng lai": "SELECT COUNT(*) FROM HoaDon WHERE MaHV IS NULL",
}.items():
    n = db.execute(sql).fetchone()[0]; fail += n <= 0
    print(f"{'OK  ' if n > 0 else 'THIẾU'} {name}: {n:,}")
print("\nKẾT QUẢ:", "PASS" if not fail else f"{fail} mục không đạt")
db.close(); os.remove(os.path.join(out, "_verify.db"))
sys.exit(1 if fail else 0)
