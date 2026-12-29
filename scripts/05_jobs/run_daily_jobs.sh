#!/usr/bin/env bash
# Chạy 1 trong 2 job hết hạn của FitLife đúng giây theo thiết kế:
#   goi  -> dbo.usp_Job_HetHanGoi   lúc 00:00:01
#   diem -> dbo.usp_Job_HetHanDiem  lúc 00:10:00
# Được gọi bởi cron trên host (xem install-cron.sh). Cron chỉ có độ phân giải
# theo phút nên script tự canh tới đúng giây rồi gọi sqlcmd trong container MSSQL.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
LOG_DIR="$ROOT_DIR/scripts/05_jobs/logs"
LOG_FILE="${FITLIFE_JOBS_LOG:-$LOG_DIR/jobs.log}"
CONTAINER="${FITLIFE_MSSQL_CONTAINER:-fitlife-mssql2022}"
DB_NAME="${FITLIFE_DB_NAME:-FitLifeHub}"
export TZ="${FITLIFE_TZ:-Asia/Ho_Chi_Minh}"

if [[ -f "$ROOT_DIR/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$ROOT_DIR/.env"
  set +a
fi
MSSQL_SA_PASSWORD="${MSSQL_SA_PASSWORD:-SqlLab_2026!Dev}"

usage() {
  cat <<EOF
Cách dùng: $(basename "$0") <goi|diem> [tùy chọn]

Job:
  goi    Chạy dbo.usp_Job_HetHanGoi   đúng 00:00:01 hằng ngày
  diem   Chạy dbo.usp_Job_HetHanDiem  đúng 00:10:00 hằng ngày

Tùy chọn:
  --now <YYYY-MM-DDTHH:MM:SS[.mmm]>  Chạy ngay với mốc @Now chỉ định (bỏ qua canh giờ)
  --no-wait                          Chạy ngay với thời điểm hiện tại (chạy thủ công)
  --dry-run                          Chỉ in lệnh sẽ chạy, không đụng SQL Server
  -h, --help                         Hiện hướng dẫn này

Biến môi trường tùy chọn:
  FITLIFE_MSSQL_CONTAINER (mặc định: fitlife-mssql2022)
  FITLIFE_DB_NAME         (mặc định: FitLifeHub)
  FITLIFE_TZ              (mặc định: Asia/Ho_Chi_Minh)
  FITLIFE_JOBS_LOG        (mặc định: scripts/05_jobs/logs/jobs.log)
EOF
}

JOB=""
NOW_OVERRIDE=""
NO_WAIT=0
DRY_RUN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --now)
      [[ $# -ge 2 ]] || { echo "Lỗi: --now cần một giá trị." >&2; exit 1; }
      NOW_OVERRIDE="$2"
      shift 2
      ;;
    --no-wait) NO_WAIT=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "Lỗi: tùy chọn không hợp lệ: $1" >&2; usage >&2; exit 1 ;;
    *)
      [[ -z "$JOB" ]] || { echo "Lỗi: chỉ nhận một tên job." >&2; exit 1; }
      JOB="$1"
      shift
      ;;
  esac
done

if [[ -z "$JOB" ]]; then
  echo "Lỗi: cần chỉ định job (goi hoặc diem)." >&2
  usage >&2
  exit 1
fi

case "$JOB" in
  goi)  PROC="dbo.usp_Job_HetHanGoi";  TARGET_HMS="00:00:01" ;;
  diem) PROC="dbo.usp_Job_HetHanDiem"; TARGET_HMS="00:10:00" ;;
  *) echo "Lỗi: job '$JOB' không hợp lệ (chỉ nhận goi hoặc diem)." >&2; exit 1 ;;
esac

if [[ ! "$DB_NAME" =~ ^[A-Za-z0-9_]+$ ]]; then
  echo "Lỗi: FITLIFE_DB_NAME chỉ được chứa chữ, số và dấu gạch dưới." >&2
  exit 1
fi
if [[ ! "$CONTAINER" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]]; then
  echo "Lỗi: FITLIFE_MSSQL_CONTAINER không hợp lệ." >&2
  exit 1
fi

ISO_RE='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]{1,3})?$'
if [[ -n "$NOW_OVERRIDE" && ! "$NOW_OVERRIDE" =~ $ISO_RE ]]; then
  echo "Lỗi: --now phải có dạng YYYY-MM-DDTHH:MM:SS[.mmm]." >&2
  exit 1
fi

log() {
  local line
  line="$(date '+%Y-%m-%d %H:%M:%S %z') [$JOB] $*"
  echo "$line"
  echo "$line" >> "$LOG_FILE"
}

mkdir -p "$LOG_DIR"
exec 9>"$LOG_DIR/$JOB.lock"
if ! flock -n 9; then
  log "Job '$JOB' đang chạy ở tiến trình khác — bỏ qua."
  exit 0
fi

# Chọn mốc @Now truyền cho procedure (ISO 8601, đã kiểm tra định dạng).
if [[ -n "$NOW_OVERRIDE" ]]; then
  AT="$NOW_OVERRIDE"
elif [[ "$NO_WAIT" -eq 1 ]]; then
  AT="$(date '+%Y-%m-%dT%H:%M:%S')"
else
  TARGET="$(date '+%Y-%m-%d')T$TARGET_HMS"
  TARGET_EPOCH="$(date -d "$TARGET" +%s)"
  NOW_EPOCH="$(date +%s)"
  if (( NOW_EPOCH < TARGET_EPOCH )); then
    log "Đợi tới $TARGET (${TARGET_EPOCH}-${NOW_EPOCH}s)..."
    while :; do
      REMAIN=$(( TARGET_EPOCH - $(date +%s) ))
      (( REMAIN <= 0 )) && break
      sleep "$REMAIN"
    done
  else
    # cron chạy trễ (máy ngủ / tải cao) hoặc gọi thủ công sau giờ: chạy bù ngay.
    log "Đã quá $TARGET, chạy bù ngay với mốc hôm nay."
  fi
  AT="$TARGET"
fi

SQL="EXEC $PROC @Now = '$AT';"

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "[dry-run] $SQL"
  echo "[dry-run] docker exec -i -e DB_NAME=$DB_NAME $CONTAINER /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P '<MSSQL_SA_PASSWORD>' -C -b -d $DB_NAME -Q \"$SQL\""
  exit 0
fi

# Mật khẩu lấy từ biến môi trường bên trong container (docker-compose env_file .env),
# không đưa lên command line của host.
run_sql() {
  docker exec -i -e DB_NAME="$DB_NAME" "$CONTAINER" \
    sh -c 'exec /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P "$MSSQL_SA_PASSWORD" -C -b -d "$DB_NAME" -Q "$1"' \
    _ "$SQL"
}

log "Bắt đầu: $SQL"
ATTEMPT=1
MAX_ATTEMPTS=3
until run_sql; do
  if (( ATTEMPT >= MAX_ATTEMPTS )); then
    log "LỖI: $PROC thất bại sau $MAX_ATTEMPTS lần thử."
    exit 1
  fi
  log "Lần thử $ATTEMPT thất bại, thử lại sau 5 giây..."
  ATTEMPT=$((ATTEMPT + 1))
  sleep 5
done
log "HOÀN TẤT: $PROC @Now='$AT'"
