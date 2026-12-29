#!/usr/bin/env python3
"""Nạp CSV vào SQL Server. DB phải vừa deploy (schema, function, proc, trigger) và CHƯA chạy seed 01-07.
    pip install pyodbc          (cần ODBC Driver 18 for SQL Server)
    export MSSQL_PWD='...'      (PowerShell: $env:MSSQL_PWD='...')
    python load.py full
"""
import argparse, csv, os, sys
from datetime import date, datetime, time
from decimal import Decimal
import pyodbc

ap = argparse.ArgumentParser()
ap.add_argument("folder")
ap.add_argument("--server", default="localhost,1433")
ap.add_argument("--db", default="FitLifeHub")
ap.add_argument("--user", default="sa")
ap.add_argument("--close-before", default="2026-06-01", help="chốt các kỳ hoa hồng trước ngày này")
A = ap.parse_args()

ORDER = """ChiNhanh TienIch ChiNhanh_TienIch NhanVien HLV LeTan NhanVienBanHang QuanLyChiNhanh LichSuCongTac
MucHoaHongPT KyHoaHong HangThanhVien GoiDichVu SanPham TonKho ThietBi HoiVien HoaDon ChiTietHoaDon
ChiTietHoaDonSP ChiTietHoaDonGoi GoiDaMua LichSuDiem LichSuHang CheckIn LichHenPT DanhGiaHLV HoaHongPT""".split()
def parse_dt(v):
    return datetime.fromisoformat(v if len(v) > 10 else v + "T00:00:00")


CONV = {"int": int, "smallint": int, "tinyint": int, "bigint": int, "decimal": Decimal, "numeric": Decimal,
        "money": Decimal, "date": date.fromisoformat, "time": time.fromisoformat, "datetime": parse_dt,
        "datetime2": parse_dt, "smalldatetime": parse_dt}
BATCH = 20000

cn = pyodbc.connect(f"DRIVER={{ODBC Driver 18 for SQL Server}};SERVER={A.server};DATABASE={A.db};"
                    f"UID={A.user};PWD={os.environ['MSSQL_PWD']};TrustServerCertificate=yes", autocommit=False)
cur = cn.cursor()
cur.fast_executemany = True

busy = [t for t in ORDER if cur.execute(f"SELECT TOP (1) 1 FROM dbo.[{t}]").fetchone()]
if busy:
    sys.exit(f"DB chưa trống ({', '.join(busy)}). Reset rồi deploy lại, không chạy seed cũ.")

for table in ORDER:
    meta = {r[0]: (r[1], r[2]) for r in cur.execute(
        """SELECT c.name, TYPE_NAME(c.system_type_id), c.is_identity FROM sys.columns c
           WHERE c.object_id = OBJECT_ID(?)""", f"dbo.{table}").fetchall()}
    with open(os.path.join(A.folder, table + ".csv"), encoding="utf-8", newline="") as f:
        rd = csv.reader(f)
        cols = next(rd)
        missing = [c for c in cols if c not in meta]
        if missing:
            sys.exit(f"{table}: DDL thiếu cột {missing}")
        conv = []
        for c in cols:
            fn = CONV.get(meta[c][0], str)
            if c == "MaThietBi" and fn is str:            # DDL dùng VARCHAR thay vì INT
                fn = lambda v: f"TB{int(v):05d}"
            conv.append(fn)
        identity = any(meta[c][1] for c in cols)
        if identity:
            cur.execute(f"SET IDENTITY_INSERT dbo.[{table}] ON")
        sql = f"INSERT dbo.[{table}] ({','.join(cols)}) VALUES ({','.join('?' * len(cols))})"
        rows, total = [], 0
        for row in rd:
            rows.append([None if v == "" else fn(v) for fn, v in zip(conv, row)])
            if len(rows) == BATCH:
                cur.executemany(sql, rows); cn.commit()
                total += len(rows); rows = []
                print(f"\r{table:18s} {total:>10,}", end="", flush=True)
        if rows:
            cur.executemany(sql, rows); total += len(rows)
        if identity:
            cur.execute(f"SET IDENTITY_INSERT dbo.[{table}] OFF")
        cn.commit()
        print(f"\r{table:18s} {total:>10,}")

cur.execute("UPDATE dbo.KyHoaHong SET TrangThai = N'Đã chốt' WHERE DATEFROMPARTS(Nam, Thang, 1) < ?",
            date.fromisoformat(A.close_before))
cn.commit()
for proc in ("dbo.usp_TongHop_DoanhThu", "dbo.usp_Job_TongHopLapDay"):
    if cur.execute("SELECT OBJECT_ID(?, 'P')", proc).fetchone()[0] is not None:
        print(f"Đang chạy {proc}...")
        cur.execute(f"EXEC {proc}")
cn.commit()
print("Xong. Nên chạy UPDATE STATISTICS (hoặc sp_updatestats) trước khi benchmark.")
