/*
  FitLife Hub - DEPLOY BASELINE (CHUA TOI UU - SCHEMA + PROGRAMMABILITY)
  Muc dich: tao CSDL o trang thai CHUA toi uu de do hieu suat baseline.
  - RESET DB + tao schema Ch2 (KHONG partition/index toi uu) + programmability.
  - Da bo cac seed 01..07 cu; du lieu duoc nap bang bo fitlife_seed_18m:
      ./seed_18m.sh --mode baseline --scale 0.05   (hoac bo --scale de nap full)

  Chay thu cong (chi tao khung DB, chua co du lieu):
    docker compose exec -w /scripts mssql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P "$MSSQL_SA_PASSWORD" -C -i deploy_baseline.sql
*/
:on error exit

PRINT N'== [0] RESET DB ==';
:r 00_reset_db.sql

PRINT N'== [1] SCHEMA (BASELINE - no partition/index optimizations) ==';
:r 01_schema/01_tables.sql
-- BO QUA: 01_schema/03_partition_checkin.sql (partition optimization)
-- BO QUA: 01_schema/02_indexes.sql (index optimization)

PRINT N'== [2] PROGRAMMABILITY ==';
:r 02_programmability/00_functions.sql
:r 02_programmability/10_procs_membership.sql
:r 02_programmability/20_procs_sales.sql
:r 02_programmability/30_procs_facility.sql
:r 02_programmability/40_procs_checkin_report.sql
:r 02_programmability/90_triggers.sql

PRINT N'== DEPLOY BASELINE SCHEMA DONE (hay nap CSV bang fitlife_seed_18m/load.py hoac ./seed_18m.sh --mode baseline) ==';
GO
