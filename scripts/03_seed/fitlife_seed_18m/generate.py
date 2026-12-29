#!/usr/bin/env python3
"""FitLife Hub: sinh dữ liệu 18 tháng bằng mô phỏng sự kiện -> CSV.
Khối lượng theo T4, lược đồ theo T2. Cùng --seed và --as-of cho cùng kết quả.
    python generate.py                 # đầy đủ (benchmark)
    python generate.py --scale 0.05    # nhỏ (test chức năng)
"""
import argparse, calendar, csv, os, random
from bisect import bisect_right
from collections import defaultdict
from datetime import date, datetime, timedelta

ap = argparse.ArgumentParser()
ap.add_argument("--as-of", default="2026-12-29T18:30:00", help="thời điểm 'hiện tại' của dữ liệu")
ap.add_argument("--scale", type=float, default=1.0)
ap.add_argument("--seed", type=int, default=20261229)
ap.add_argument("--out", default="out")
A = ap.parse_args()
R = random.Random(A.seed)
NOW = datetime.fromisoformat(A.as_of)
TODAY = NOW.date()
S = A.scale


def addm(d, m):
    """Cộng tháng giống DATEADD(MONTH, ...) của SQL Server."""
    y, mo = divmod(d.month - 1 + m, 12)
    y += d.year
    mo += 1
    return date(y, mo, min(d.day, calendar.monthrange(y, mo)[1]))


ONE = timedelta(days=1)
START = addm(TODAY.replace(day=1), -17)                 # tròn 18 tháng lịch
NDAYS = (TODAY - START).days + 1
BR = list(range(1, 13))
day = lambda i: START + timedelta(days=i)
ts = lambda d, h=0, m=0, s=0: datetime(d.year, d.month, d.day, h, m, s)
iso = lambda t: t.isoformat()

os.makedirs(A.out, exist_ok=True)
COUNTS = {}


class Table:
    def __init__(self, name, cols):
        self.name, self.n = name, 0
        self.f = open(os.path.join(A.out, name + ".csv"), "w", newline="", encoding="utf-8")
        self.w = csv.writer(self.f)
        self.w.writerow(cols.split())

    def add(self, *row):
        self.w.writerow(["" if v is None else v for v in row])
        self.n += 1

    def close(self):
        self.f.close()
        COUNTS[self.name] = self.n


def dump(name, cols, rows):
    t = Table(name, cols)
    for r in rows:
        t.add(*r)
    t.close()


# ---------------------------------------------------------------- danh mục
CITIES = ["Quận 1 TP.HCM", "Quận 3 TP.HCM", "Quận 7 TP.HCM", "Thủ Đức TP.HCM", "Ba Đình Hà Nội",
          "Cầu Giấy Hà Nội", "Hải Châu Đà Nẵng", "Ninh Kiều Cần Thơ", "Lê Chân Hải Phòng",
          "Biên Hòa Đồng Nai", "Nha Trang Khánh Hòa", "Vũng Tàu"]
BR_W = [14, 12, 11, 10, 10, 9, 8, 6, 6, 6, 4, 4]          # chi nhánh đông/vắng khác nhau
dump("ChiNhanh", "MaCN TenCN DiaChi SDT GioMo GioDong SucChua TrangThai",
     [(c, f"FitLife {CITIES[c-1]}", f"{10+c*7} Đường Số {c}, {CITIES[c-1]}", f"090{c:07d}",
       "06:00:00", "22:00:00", 120 + BR_W[c-1] * 20, "Đang hoạt động") for c in BR])
AMEN = ["Gym", "Yoga", "Personal Training", "Spa/Sauna"]
dump("TienIch", "MaTI TenTI", [(i + 1, n) for i, n in enumerate(AMEN)])
dump("ChiNhanh_TienIch", "MaCN MaTI", [(c, i + 1) for c in BR for i in range(4)])
dump("HangThanhVien", "MaHang TenHang DiemToiThieu TyLeGiamGia",
     [(1, "Silver", 0, "0.000"), (2, "Gold", 200, "0.050"), (3, "Platinum", 500, "0.100")])

PKG = [  # (tên, loại, tháng, buổi PT, giá) - 12 gói đầu giữ nguyên 01_seed_catalog.sql
    ("Gym 3 tháng", "Gym", 3, None, 1500000), ("Gym 6 tháng", "Gym", 6, None, 2700000),
    ("Gym 12 tháng", "Gym", 12, None, 4800000), ("Yoga 3 tháng", "Yoga", 3, None, 1800000),
    ("Yoga 6 tháng", "Yoga", 6, None, 3200000), ("Yoga 12 tháng", "Yoga", 12, None, 5800000),
    ("Spa 3 tháng", "Spa", 3, None, 2000000), ("Spa 6 tháng", "Spa", 6, None, 3600000),
    ("Spa 12 tháng", "Spa", 12, None, 6500000),
    ("PT 1-1 12 buổi (3 tháng)", "PT 1-1", 3, 12, 3600000),
    ("PT 1-1 24 buổi (6 tháng)", "PT 1-1", 6, 24, 6600000),
    ("PT 1-1 48 buổi (12 tháng)", "PT 1-1", 12, 48, 12000000),
    ("Gym Premium 3 tháng", "Gym", 3, None, 2400000), ("Gym Premium 12 tháng", "Gym", 12, None, 7900000),
    ("Yoga Premium 6 tháng", "Yoga", 6, None, 4900000), ("Spa Premium 6 tháng", "Spa", 6, None, 5400000),
    ("Gym Sinh viên 6 tháng", "Gym", 6, None, 2100000),
    ("PT 1-1 24 buổi Chuyên sâu (3 tháng)", "PT 1-1", 3, 24, 8400000),
    ("PT 1-1 36 buổi (6 tháng)", "PT 1-1", 6, 36, 9600000),
    ("PT 1-1 96 buổi (12 tháng)", "PT 1-1", 12, 96, 22000000),
]
dump("GoiDichVu", "MaGoi TenGoi LoaiGoi ThoiHan SoBuoiPT GiaBan",
     [(i + 1, *p) for i, p in enumerate(PKG)])
PKG_W = [19, 14, 10, 9, 6, 5, 7, 4, 2, 7, 5, 2, 4, 2, 3, 2, 5, 1, 1, 0]
VIP_PKG = [12, 20, 18, 19, 14]      # gói giá cao cho nhóm chi tiêu lớn
VIP_W = [30, 30, 15, 15, 10]
PKG_IDS = list(range(1, 21))

CATS = [("Whey protein", 650000, 1900000), ("Bình nước", 60000, 350000), ("Thảm yoga", 180000, 900000),
        ("Phụ kiện tập", 80000, 700000), ("Đồ uống dinh dưỡng", 25000, 90000)]
PRODUCTS = []
for i in range(1, 201):
    cat, lo, hi = CATS[(i - 1) % 5]
    PRODUCTS.append((i, f"{cat} mẫu {i:03d}", R.randrange(lo, hi + 1, 5000), cat))
dump("SanPham", "MaSP TenSP GiaBan LoaiSP", PRODUCTS)
SP_PRICE = {p[0]: p[2] for p in PRODUCTS}
SP_W = [1 / (1 + (i % 37)) for i in range(200)]           # có sản phẩm bán chạy
SP_CUM = [sum(SP_W[:i + 1]) for i in range(200)]
dump("TonKho", "MaSP MaCN SoLuongTon",
     [(p, c, R.choice([0, 3, 8]) if R.random() < .04 else R.randint(10, 250))
      for p in range(1, 201) for c in BR])

devices, GATES, DESK, dev_rows = 0, defaultdict(list), {}, []
for c in BR:
    for name in ["Cổng chính - vào ra", "Cổng phụ - vào ra", "Cổng bãi xe", "Quầy lễ tân"]:
        devices += 1
        broken = c == 12 and name == "Cổng bãi xe"
        dev_rows.append((devices, name, c, "Bảo trì" if broken else "Hoạt động"))
        if name == "Quầy lễ tân":
            DESK[c] = devices
        elif not broken:
            GATES[c].append(devices)
dump("ThietBi", "MaThietBi TenThietBi MaCN TrangThai", dev_rows)

# ---------------------------------------------------------------- nhân sự
HO = "Nguyễn Trần Lê Phạm Hoàng Phan Vũ Đặng Bùi Đỗ".split()
NAM = ["Văn Minh", "Quốc Anh", "Đức Huy", "Hải Long", "Gia Bảo", "Tuấn Kiệt"]
NU = ["Thị Lan", "Ngọc Mai", "Thu Trang", "Phương Linh", "Khánh Chi", "Thanh Hà"]
ROLES = {"HLV": (120, 36, 14_000_000), "Lễ tân": (72, 22, 8_000_000),
         "Nhân viên bán hàng": (96, 32, 8_500_000), "Quản lý chi nhánh": (12, 0, 22_000_000)}
staff, hist = [], {}          # hist[nv] = [[từ, đến|None, cn]]


def hire(role, branch, since):
    nv = len(staff) + 1
    staff.append(dict(id=nv, role=role, left=False,
                      name=f"{R.choice(HO)} {R.choice(NAM + NU)}",
                      salary=ROLES[role][2] + R.randrange(-10, 21) * 100000))
    hist[nv] = [[since, None, branch]]
    return nv


for role, (active, _, _) in ROLES.items():
    for i in range(active):
        hire(role, i % 12 + 1, date(2025, 1, 1))          # MaNV 1: HLV tại CN1 (KT-06)

KT06_DAY = date(2026, 6, 16)
events = []
for role, (_, left, _) in ROLES.items():
    events += [(R.randint(30, NDAYS - 2), "quit", role) for _ in range(left)]
n_tr = 90
events += [(R.randint(20, NDAYS - 2), "move", None) for _ in range(n_tr - 1)]
if START < KT06_DAY < TODAY:
    events.append(((KT06_DAY - START).days, "kt06", None))
events.sort()


def move(nv, d, branch):
    hist[nv][-1][1] = d - ONE
    hist[nv].append([d, None, branch])


for i, kind, role in events:
    d = day(i)
    cur = [s for s in staff if not s["left"] and s["id"] != 1 and hist[s["id"]][-1][0] < d]
    if kind == "kt06":
        move(1, d, 2)
    elif kind == "quit":
        v = R.choice([s for s in cur if s["role"] == role])
        v["left"] = True
        hist[v["id"]][-1][1] = d - ONE
        hire(role, hist[v["id"]][-1][2], d)                # người thay thế
    else:
        size = defaultdict(int)
        for s in staff:
            if not s["left"]:
                size[(s["role"], hist[s["id"]][-1][2])] += 1
        v = R.choice([s for s in cur if s["role"] != "Quản lý chi nhánh"
                      and size[(s["role"], hist[s["id"]][-1][2])] > 3])
        old = hist[v["id"]][-1][2]
        move(v["id"], d, min((b for b in BR if b != old), key=lambda b: (size[(v["role"], b)], R.random())))

dump("NhanVien", "MaNV HoTen SDT LuongCoBan TrangThai ChucVu",
     [(s["id"], s["name"], f"091{s['id']:07d}", s["salary"], "Đã nghỉ" if s["left"] else "Đang làm", s["role"])
      for s in staff])
for tbl, role in [("HLV", "HLV"), ("LeTan", "Lễ tân"), ("NhanVienBanHang", "Nhân viên bán hàng")]:
    dump(tbl, "MaNV", [(s["id"],) for s in staff if s["role"] == role])
dump("QuanLyChiNhanh", "MaNV MaCN",
     [(s["id"], hist[s["id"]][-1][2]) for s in staff if s["role"] == "Quản lý chi nhánh"])
dump("LichSuCongTac", "MaNV NgayBatDau MaCN NgayKetThuc",
     [(nv, a, c, b) for nv, segs in hist.items() for a, b, c in segs])

# AT[(role, cn, d)] = nhân viên đang công tác đúng ngày d (kể cả 14 ngày tới)
AT = defaultdict(list)
for s in staff:
    for a, b, c in hist[s["id"]]:
        d = max(a, START)
        while d <= min(b or TODAY + 14 * ONE, TODAY + 14 * ONE):
            AT[(s["role"], c, d)].append(s["id"])
            d += ONE


def branch_of(nv, d):
    segs = hist[nv]
    return segs[bisect_right([x[0] for x in segs], d) - 1][2]


# ---------------------------------------------------------------- hội viên và gói
members, packs = [], []


def join(d, home=None):
    n = len(members) + 1
    pre, sdt = ("9", "09") if n <= 50 else ("8", "08")
    k = n if n <= 50 else n - 50
    female = R.random() < .48
    members.append(dict(
        id=n, reg=d, home=home or R.choices(BR, BR_W)[0],
        name=f"{R.choice(HO)} {R.choice(NU if female else NAM)}",
        sex="Khác" if R.random() < .01 else ("Nữ" if female else "Nam"),
        born=date(1965, 1, 1) + timedelta(days=int(R.triangular(0, 15500, 12000))),
        cccd=f"{pre}{k:011d}", sdt=f"{sdt}{k:08d}",
        mail=f"hv{n}@example.com" if R.random() < .4 else None,
        engage=R.lognormvariate(0, .55), points=0, packs=[], **dict(zip(("vip", "mid"), (lambda x: (x < .02, .02 <= x < .16))(R.random())))))
    return members[-1]


def buy_pack(m, d, pid=None):
    if not pid:
        pid = R.choices(VIP_PKG, VIP_W)[0] if m["vip"] and R.random() < .8 else R.choices(PKG_IDS, PKG_W)[0]
    p = dict(m=m, pid=pid, start=d, end=addm(d, PKG[pid - 1][2]), when=None)
    packs.append(p)
    m["packs"].append(p)
    return p


def lifecycle(m):
    p = buy_pack(m, m["reg"])
    while True:
        # mua thêm gói bổ trợ giữa kỳ (PT, Spa...)
        if R.random() < (.6 if m["vip"] else .17):
            d = p["start"] + timedelta(days=R.randint(5, max(6, (p["end"] - p["start"]).days - 10)))
            if d <= TODAY:
                buy_pack(m, d)
        d = p["end"] + timedelta(days=int(R.triangular(-14, 45, 0)))
        if d > TODAY or R.random() > (.93 if m["vip"] else .66):                  # nghỉ tập (churn)
            break
        p = buy_pack(m, d)


kt = join(START, home=1)                                   # HV mẫu cho KT-04
kt.update(name="HV KT04 Test", cccd="999999999999", sdt="0999999999", engage=1.0)
buy_pack(kt, START, 3)
for _ in range(round(20000 * S)):
    lifecycle(join(day(R.randint(0, 89))))
for _ in range(round(21600 * S)):
    lifecycle(join(day(R.randint(0, NDAYS - 1))))

# ---------------------------------------------------------------- lịch PT
HOURS = list(range(6, 22))
HW = [5, 8, 8, 5, 3, 2, 3, 3, 3, 4, 6, 12, 13, 11, 7, 3]
slots = defaultdict(set)          # (hlv, ngày) -> giờ đã bận
pt_day = {}                       # (hv, ngày) -> (giờ, cn, trạng thái)
sessions = []
HORIZON = TODAY + 14 * ONE
for p in sorted((p for p in packs if PKG[p["pid"] - 1][1] == "PT 1-1"), key=lambda x: x["start"]):
    m, total = p["m"], PKG[p["pid"] - 1][3]
    lo, hi = p["start"] + ONE, min(p["end"], HORIZON)
    if lo > hi:
        continue
    frac = min(1.0, ((hi - lo).days + 1) / max(1, (p["end"] - p["start"]).days))
    use = min(total, round(total * min(1.0, frac * 1.15) * R.uniform(.5, .8)))
    window = [lo + timedelta(days=i) for i in range((hi - lo).days + 1)]
    window = [d for d in window if (m["id"], d) not in pt_day]
    days = R.sample(window, min(len(window), use + round(use * .12)))
    for k, d in enumerate(days):
        cancel = k >= use
        cn = m["home"]
        coaches = AT[("HLV", cn, d)]
        for _ in range(12):
            h, hlv = R.choices(HOURS, HW)[0], R.choice(coaches)
            if h not in slots[(hlv, d)]:
                slots[(hlv, d)].add(h)
                when = ts(d, h)
                status = "Hủy" if cancel else ("Đã đặt" if when + timedelta(hours=1) > NOW else "Đã hoàn thành")
                sessions.append((p, hlv, cn, when, status))
                pt_day[(m["id"], d)] = (h, cn, status)
                break

# ---------------------------------------------------------------- check-in, mua lẻ
for m in members:
    act = set()
    for p in m["packs"]:
        d, end = p["start"] + ONE, min(p["end"], TODAY)
        while d <= end:
            act.add(d)
            d += ONE
    m["active"] = sorted(act)
target = 5_400_000 * S
weighted = sum(len(m["active"]) * m["engage"] for m in members)
BASE = target / weighted * 1.04
retail_target = 189_000 * S - 1000
RETAIL_P = min(.2, retail_target * .62 / target)

ci = Table("CheckIn", "MaHV MaThietBi MaCN ThoiGianVao ThoiGianRa")
retail = []                       # (thời điểm, cn, hv|None)
for m in members:
    act = m["active"]
    if not act:
        continue
    k = min(len(act), int(len(act) * min(.9, BASE * m["engage"]) + R.random()))
    visit = set(R.sample(act, k))
    visit |= {d for (d) in act if pt_day.get((m["id"], d), (0, 0, "Hủy"))[2] != "Hủy"}
    for d in sorted(visit):
        pt = pt_day.get((m["id"], d))
        if pt and pt[2] != "Hủy":
            h, cn = pt[0], pt[1]
            vao = max(ts(d, 6), ts(d, h) - timedelta(minutes=R.randint(5, 25)))
            ra = min(ts(d, 22), ts(d, h) + timedelta(minutes=60 + R.randint(0, 40)))
        else:
            cn = m["home"] if R.random() < .87 else R.choice(BR)
            h = R.choices(HOURS, HW)[0]
            vao = ts(d, h, R.randrange(60), R.randrange(60))
            ra = min(ts(d, 22), vao + timedelta(minutes=int(R.triangular(40, 160, 80))))
            if ra <= vao:
                ra = vao + timedelta(minutes=10)
        if vao > NOW:
            continue
        gate = DESK[cn] if R.random() < .01 else R.choice(GATES[cn])
        ci.add(m["id"], gate, cn, iso(vao), None if ra > NOW else iso(ra))
        if m is not kt and R.random() < RETAIL_P * (4 if m["vip"] else 3 if m["mid"] else .75):
            retail.append((min(NOW, vao + timedelta(minutes=R.randint(2, 30))), cn, m))
ci.close()

while len(retail) < retail_target:                         # khách vãng lai
    d = day(R.randrange(NDAYS))
    t = ts(d, R.choices(HOURS, HW)[0], R.randrange(60), R.randrange(60))
    if t <= NOW:
        retail.append((t, R.choices(BR, BR_W)[0], None))
for i in range(1000):                                      # KT-04: 1000 hóa đơn còn hạn
    retail.append((ts(TODAY - timedelta(days=1 + i % 359), 10, i % 60, i % 57), 1, kt))

# ---------------------------------------------------------------- hóa đơn (theo thời gian)
invoices = [(t, cn, m, None) for t, cn, m in retail]
for p in packs:
    m, d = p["m"], p["start"]
    t = ts(d, R.randint(8, 20), R.randrange(60), R.randrange(60))
    if t > NOW:
        t = max(ts(d, 6), NOW - timedelta(minutes=R.randint(1, 600)))
    invoices.append((t, m["home"], m, p))
invoices.sort(key=lambda x: (x[0], x[2]["id"] if x[2] else 0))

hd = Table("HoaDon", "MaHD NgayLap MaNVLap MaHV MaCN GiamGia HinhThucThanhToan")
ct = Table("ChiTietHoaDon", "MaHD STT DonGia SoLuong ThoiGianLap")
ctsp = Table("ChiTietHoaDonSP", "MaHD STT MaSP")
ctg = Table("ChiTietHoaDonGoi", "MaHD STT MaGoi")
gdm = Table("GoiDaMua", "MaGoiDM NgayBatDau NgayHetHan TrangThai MaHV MaGoi MaHD STT")
ld = Table("LichSuDiem", "MaHD MaHV ThoiDiem SoDiem TrangThaiXet")
lh = Table("LichSuHang", "MaHV ThoiDiemHieuLuc MaHang")
tier = lambda pts: 3 if pts >= 500 else 2 if pts >= 200 else 1
RATE = {1: 0, 2: 5, 3: 10}
ledger, cur_tier, last_at = defaultdict(list), {}, {}
CUT = addm(TODAY, -12)


def expiry_day(d):
    """Ngày đầu tiên job coi điểm lập ngày d là quá 12 tháng."""
    x = addm(d, 12)
    while addm(x, -12) <= d:
        x += ONE
    return x


def set_tier(m, when):
    mid, t = m["id"], tier(m["points"])
    if cur_tier.get(mid) != t:
        if mid in last_at and when <= last_at[mid]:
            when = last_at[mid] + timedelta(seconds=1)
        lh.add(mid, iso(when), t)
        cur_tier[mid], last_at[mid] = t, when


def expire(m, upto):
    q = ledger[m["id"]]
    while q and q[0][0] <= upto:
        x = q[0][0]
        while q and q[0][0] == x:
            m["points"] -= q.pop(0)[1]
        set_tier(m, ts(x, 0, 10))


for m in members:
    cur_tier[m["id"]], last_at[m["id"]] = 1, ts(m["reg"])
    lh.add(m["id"], iso(ts(m["reg"])), 1)

for mahd, (t, cn, m, p) in enumerate(invoices, 1):
    d = t.date()
    role = "Lễ tân" if p or R.random() < .25 else "Nhân viên bán hàng"
    seller = R.choice(AT[(role, cn, d)])
    if p:
        lines = [(PKG[p["pid"] - 1][4], 1)]
    elif m is kt:
        lines = [(150000, 1, 1)]
    else:
        lines = []
        for _ in range(R.choices([1, 2, 3], [62, 27, 11])[0]):
            sp = bisect_right(SP_CUM, R.random() * SP_CUM[-1]) + 1
            qty = R.choices([1, 2, 3], [80, 15, 5])[0] * (3 if m and m["vip"] else 2 if m and m["mid"] else 1)
            lines.append((SP_PRICE[sp], qty, sp))
    total = sum(x[0] * x[1] for x in lines)
    discount = 0
    if m:
        expire(m, d)
        discount = total * RATE[cur_tier[m["id"]]] // 100
    hd.add(mahd, d, seller, m["id"] if m else None, cn, discount,
           R.choices(["Tiền mặt", "VNPay", "Thẻ"], [30, 45, 25])[0])
    for stt, line in enumerate(lines, 1):
        ct.add(mahd, stt, line[0], line[1], iso(t))
        if p:
            ctg.add(mahd, stt, p["pid"])
            p["mahd"], p["stt"] = mahd, stt
        else:
            ctsp.add(mahd, stt, line[2])
    if p:
        p["id"] = gdm.n + 1
        gdm.add(p["id"], p["start"], p["end"], "Hết hạn" if p["end"] < TODAY else "Còn hiệu lực",
                m["id"], p["pid"], mahd, 1)
    pts = total // 100000
    if m and pts:
        ld.add(mahd, m["id"], iso(ts(d)), pts, "Hết hạn" if d < CUT else "Còn hạn")
        ledger[m["id"]].append((expiry_day(d), pts))
        m["points"] += pts
        set_tier(m, t)
for m in members:
    expire(m, TODAY)
for t in (hd, ct, ctsp, ctg, gdm, ld, lh):
    t.close()
dump("HoiVien", "MaHV HoTenHV GioiTinh NgaySinh CCCD SDTHV Email NgayDangKy DiemTichLuy",
     [(m["id"], m["name"], m["sex"], m["born"], m["cccd"], m["sdt"], m["mail"], m["reg"], m["points"])
      for m in members])

# ---------------------------------------------------------------- PT, đánh giá, hoa hồng
sessions.sort(key=lambda s: s[3])
lich = Table("LichHenPT", "MaLichHen MaHV MaGoiDM MaHLV MaCN ThoiGianBatDau ThoiGianKetThuc TrangThai")
rate = Table("DanhGiaHLV", "MaLichHen DiemDanhGia NhanXet NgayDG")
commission = defaultdict(int)
NOTES = ["HLV nhiệt tình", "Hướng dẫn kỹ, đúng giờ", "Bài tập phù hợp", "Cần giải thích rõ hơn", None, None, None]
for i, (p, hlv, cn, when, status) in enumerate(sessions, 1):
    end_pt = when + timedelta(hours=1)
    lich.add(i, p["m"]["id"], p["id"], hlv, cn, iso(when), iso(end_pt), status)
    if status == "Đã hoàn thành":
        d = when.date()
        if (d.year, d.month) < (TODAY.year, TODAY.month):
            commission[(hlv, cn, d.month, d.year)] += 1
        if R.random() < .43:
            dg_at = min(NOW, end_pt + timedelta(days=R.randint(0, 3), minutes=R.randint(5, 180)))
            rate.add(i, R.choices([1, 2, 3, 4, 5], [2, 5, 13, 35, 45])[0], R.choice(NOTES), iso(dg_at))
lich.close()
rate.close()

MUC = [(date(2025, 1, 1), 100000), (date(2026, 1, 1), 120000), (date(2026, 10, 1), 140000)]
dump("MucHoaHongPT", "NgayApDung SoTien", MUC)
periods, d = [], date(START.year, START.month, 1)
while d <= TODAY:
    periods.append((d.month, d.year, max(x for x, _ in MUC if x <= d), "Chưa chốt"))
    d = addm(d, 1)
dump("KyHoaHong", "Thang Nam NgayApDung TrangThai", periods)
dump("HoaHongPT", "MaNV MaCN Thang Nam SoBuoi", [(*k, v) for k, v in sorted(commission.items())])

for name, n in COUNTS.items():
    print(f"{name:20s} {n:>10,}")
