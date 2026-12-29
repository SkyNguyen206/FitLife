#!/usr/bin/env bash
# Cài / gỡ 2 dòng cron cho FitLife mà không ghi đè các entry cron khác.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
JOBS_DIR="$ROOT_DIR/scripts/05_jobs"
TEMPLATE="$JOBS_DIR/crontab.fitlife"
RUNNER="$JOBS_DIR/run_daily_jobs.sh"
BEGIN="# BEGIN FITLIFE DAILY JOBS"
END="# END FITLIFE DAILY JOBS"

DRY_RUN=0
UNINSTALL=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --uninstall) UNINSTALL=1; shift ;;
    -h|--help)
      cat <<EOF
Cách dùng: $(basename "$0") [--dry-run | --uninstall]
  (mặc định)  Thêm/cập nhật khối cron FitLife vào crontab của user hiện tại
  --dry-run   Chỉ in nội dung sẽ cài, không sửa crontab
  --uninstall Gỡ khối cron FitLife, giữ nguyên các dòng cron khác
EOF
      exit 0
      ;;
    *) echo "Lỗi: tham số không hợp lệ: $1" >&2; exit 1 ;;
  esac
done

build_block() {
  printf '%s\n' "$BEGIN"
  while IFS= read -r line; do
    printf '%s\n' "${line//__REPO_DIR__/$ROOT_DIR}"
  done < "$TEMPLATE"
  printf '%s\n' "$END"
}

strip_block() {
  awk -v b="$BEGIN" -v e="$END" '
    $0 == b { inside = 1; next }
    inside && $0 == e { inside = 0; next }
    !inside { print }
  '
}

trim_blank_lines() {
  awk 'NF { seen = 1 } seen { line[++n] = $0 } END { for (i = 1; i <= n; i++) print line[i] }'
}

CURRENT="$(crontab -l 2>/dev/null || true)"
KEPT="$(printf '%s\n' "$CURRENT" | strip_block | trim_blank_lines)"

if [[ "$UNINSTALL" -eq 1 ]]; then
  if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "[dry-run] Sẽ gỡ khối $BEGIN ... $END khỏi crontab."
    exit 0
  fi
  NEW_CRONTAB="$KEPT"
else
  BLOCK="$(build_block)"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf '%s\n' "$BLOCK"
    exit 0
  fi
  NEW_CRONTAB="$(printf '%s\n%s\n' "$KEPT" "$BLOCK" | trim_blank_lines)"
fi

chmod +x "$RUNNER"
mkdir -p "$JOBS_DIR/logs"

if [[ -n "$NEW_CRONTAB" ]]; then
  printf '%s\n' "$NEW_CRONTAB" | crontab -
else
  crontab -r 2>/dev/null || true
fi

echo "=== crontab hiện tại ==="
crontab -l
echo "=== Log job: $JOBS_DIR/logs/jobs.log (lỗi cron: cron.log) ==="
