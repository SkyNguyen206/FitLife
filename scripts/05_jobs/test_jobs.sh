#!/usr/bin/env bash
# Kiểm thử cấu hình lịch job mà không gọi SQL Server (dùng --dry-run).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
JOBS_DIR="$ROOT_DIR/scripts/05_jobs"
RUNNER="$JOBS_DIR/run_daily_jobs.sh"
INSTALLER="$JOBS_DIR/install-cron.sh"

assert_contains() {
  local text="$1" needle="$2" label="$3"
  if [[ "$text" != *"$needle"* ]]; then
    echo "FAIL: $label — không chứa '$needle'" >&2
    echo "--- output ---" >&2
    echo "$text" >&2
    exit 1
  fi
  echo "PASS: $label"
}

assert_fails() {
  local label="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    echo "FAIL: $label — lẽ ra phải lỗi" >&2
    exit 1
  fi
  echo "PASS: $label"
}

for f in "$RUNNER" "$INSTALLER"; do
  [[ -f "$f" ]] || { echo "FAIL: thiếu $f" >&2; exit 1; }
  echo "PASS: có $f"
done

out="$("$RUNNER" --help)"
assert_contains "$out" "goi" "help nêu job goi"
assert_contains "$out" "diem" "help nêu job diem"

out="$("$RUNNER" goi --dry-run)"
assert_contains "$out" "dbo.usp_Job_HetHanGoi" "dry-run goi gọi đúng proc"
assert_contains "$out" "00:00:01" "dry-run goi đúng giây 00:00:01"

out="$("$RUNNER" diem --dry-run)"
assert_contains "$out" "dbo.usp_Job_HetHanDiem" "dry-run diem gọi đúng proc"
assert_contains "$out" "00:10:00" "dry-run diem đúng giây 00:10:00"

out="$("$RUNNER" goi --now 2000-01-01T00:00:01 --dry-run)"
assert_contains "$out" "2000-01-01T00:00:01" "dry-run tôn trọng --now"

assert_fails "từ chối tên job lạ" "$RUNNER" unknown --dry-run
assert_fails "từ chối --now sai định dạng" "$RUNNER" goi --now "2026-01-01; DROP TABLE x" --dry-run
assert_fails "từ chối thiếu tham số job" "$RUNNER" --dry-run

out="$("$INSTALLER" --dry-run)"
assert_contains "$out" "0 0 * * *" "crontab có lịch 00:00"
assert_contains "$out" "10 0 * * *" "crontab có lịch 00:10"
assert_contains "$out" "$ROOT_DIR/scripts/05_jobs/run_daily_jobs.sh goi" "crontab trỏ đúng script goi"
assert_contains "$out" "$ROOT_DIR/scripts/05_jobs/run_daily_jobs.sh diem" "crontab trỏ đúng script diem"
assert_contains "$out" "TZ=Asia/Ho_Chi_Minh" "crontab đặt múi giờ"

echo "=== Tất cả kiểm thử cấu hình job PASS ==="
