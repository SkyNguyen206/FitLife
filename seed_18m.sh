#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SEED_DIR="$ROOT_DIR/scripts/03_seed/fitlife_seed_18m"

# Đọc biến môi trường từ .env nếu có
if [[ -f "$ROOT_DIR/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$ROOT_DIR/.env"
  set +a
fi

MSSQL_SA_PASSWORD="${MSSQL_SA_PASSWORD:-SqlLab_2026!Dev}"
MSSQL_PORT="${MSSQL_PORT:-1433}"
MODE="optimized"
SCALE="1.0"
AS_OF="2026-12-29T18:30:00"
OUT_DIR=""
ONLY_CSV=0
SKIP_GENERATE=0

if [[ -x "$ROOT_DIR/.venv/bin/python" ]]; then
  PY="$ROOT_DIR/.venv/bin/python"
else
  PY="python3"
fi

usage() {
  cat <<EOF
Cách dùng: ./seed_18m.sh [tùy chọn]

Tùy chọn:
  --mode <kiểu>      optimized (mặc định, có partition + index) hoặc baseline (chưa tối ưu)
  --scale <số>       Tỷ lệ dữ liệu (mặc định: 1.0 ~ 5,5 triệu CheckIn; dùng 0.05 để test nhanh)
  --as-of <datetime> Mốc "hiện tại" (mặc định: 2026-12-29T18:30:00)
  --out <thư mục>    Thư mục xuất CSV (mặc định: scripts/03_seed/fitlife_seed_18m/out hoặc small nếu scale < 1)
  --only-csv         Chỉ sinh CSV và chạy verify.py, không chạm vào SQL Server
  --skip-generate    Bỏ qua bước generate.py, dùng CSV sẵn có để verify và nạp vào SQL Server
  -h, --help         Hiện hướng dẫn này

Ví dụ:
  ./seed_18m.sh --scale 0.05                 # Bản 5%, optimized (sẵn sàng chạy web app)
  ./seed_18m.sh --mode baseline --scale 0.05 # Bản 5%, baseline (đo hiệu năng trước tối ưu)
  ./seed_18m.sh                              # Bản full 18 tháng (~5,5M dòng), optimized
  ./seed_18m.sh --only-csv                   # Chỉ tạo file CSV trong out/ và kiểm tra verify.py
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --mode) MODE="$2"; shift 2 ;;
    --scale) SCALE="$2"; shift 2 ;;
    --as-of) AS_OF="$2"; shift 2 ;;
    --out) OUT_DIR="$2"; shift 2 ;;
    --only-csv) ONLY_CSV=1; shift ;;
    --skip-generate) SKIP_GENERATE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Tham số không hợp lệ: $1"; usage; exit 1 ;;
  esac
done

if [[ "$MODE" != "optimized" && "$MODE" != "baseline" ]]; then
  echo "Lỗi: --mode chỉ nhận 'optimized' hoặc 'baseline' (nhận '$MODE')."
  exit 1
fi

if [[ -z "$OUT_DIR" ]]; then
  if [[ "$SCALE" == "1" || "$SCALE" == "1.0" ]]; then
    OUT_DIR="$SEED_DIR/out"
  else
    OUT_DIR="$SEED_DIR/small"
  fi
fi

echo "=== [1/4] Sinh dataset 18 tháng (scale=$SCALE, as-of=$AS_OF, python=$PY) ==="
if [[ "$SKIP_GENERATE" -eq 0 ]]; then
  "$PY" "$SEED_DIR/generate.py" --scale "$SCALE" --as-of "$AS_OF" --out "$OUT_DIR"
else
  echo "Bỏ qua generate.py (--skip-generate)."
fi

echo "=== [2/4] Kiểm định dữ liệu bằng verify.py (SQLite) ==="
"$PY" "$SEED_DIR/verify.py" "$OUT_DIR" "$AS_OF"

if [[ "$ONLY_CSV" -eq 1 ]]; then
  echo "Hoàn tất (--only-csv). Dữ liệu CSV nằm tại: $OUT_DIR"
  exit 0
fi

DEPLOY_SQL="deploy_${MODE}.sql"
echo "=== [3/4] Khởi động SQL Server và chạy $DEPLOY_SQL (reset DB + schema + programmability) ==="
cd "$ROOT_DIR"
docker compose up -d mssql

echo "Đang chờ SQL Server sẵn sàng..."
for _ in $(seq 1 30); do
  if docker compose exec -T mssql /opt/mssql-tools18/bin/sqlcmd \
    -S localhost -U sa -P "$MSSQL_SA_PASSWORD" -C -Q "SELECT 1" >/dev/null 2>&1; then
    break
  fi
  sleep 2
done

docker compose exec -T -w /scripts mssql /opt/mssql-tools18/bin/sqlcmd \
  -S localhost -U sa -P "$MSSQL_SA_PASSWORD" -C -I -b -f 65001 -i "$DEPLOY_SQL"

echo "=== [4/4] Nạp CSV vào SQL Server (FitLifeHub, mode=$MODE) ==="
export MSSQL_PWD="$MSSQL_SA_PASSWORD"
if "$PY" -c "import pyodbc; assert 'ODBC Driver 18 for SQL Server' in pyodbc.drivers()" >/dev/null 2>&1; then
  echo "Dùng load.py ($PY + ODBC Driver 18)..."
  "$PY" "$SEED_DIR/load.py" "$OUT_DIR" --server "localhost,$MSSQL_PORT"
else
  echo "Chưa có pyodbc/ODBC Driver 18 -> dùng fallback Node loader (load_mssql.js)..."
  node "$SEED_DIR/load_mssql.js" "$OUT_DIR" --server "localhost,$MSSQL_PORT"
fi

echo "Cập nhật thống kê (sp_updatestats)..."
docker compose exec -T mssql /opt/mssql-tools18/bin/sqlcmd \
  -S localhost -U sa -P "$MSSQL_SA_PASSWORD" -C -d FitLifeHub -Q "EXEC sp_updatestats;" >/dev/null

echo "=== HOÀN TẤT NẠP DATASET FITLIFE HUB (mode=$MODE) ==="
