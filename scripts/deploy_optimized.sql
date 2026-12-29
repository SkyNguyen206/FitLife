/*
  FitLife Hub - DEPLOY OPTIMIZED (DA TOI UU - SCHEMA + PROGRAMMABILITY)
  Muc dich: tao CSDL da toi uu (partition + index) san sang nap dataset 18 thang.
  - RESET DB + schema Ch2 + partition/index toi uu + programmability.
  - Da bo cac seed 01..07 cu; du lieu duoc nap bang bo fitlife_seed_18m:
      ./seed_18m.sh --scale 0.05   (hoac ./seed_18m.sh de nap full)

  Chay thu cong (chi tao khung DB, chua co du lieu):
    docker compose exec -w /scripts mssql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P "$MSSQL_SA_PASSWORD" -C -i deploy_optimized.sql
*/
:on error exit

PRINT N'== [0] RESET DB ==';
:r 00_reset_db.sql

PRINT N'== [1] SCHEMA (OPTIMIZED - partition + indexes) ==';
:r 01_schema/01_tables.sql
:r 01_schema/03_partition_checkin.sql
:r 01_schema/02_indexes.sql

PRINT N'== [2] PROGRAMMABILITY ==';
:r 02_programmability/00_functions.sql
:r 02_programmability/10_procs_membership.sql
:r 02_programmability/20_procs_sales.sql
:r 02_programmability/30_procs_facility.sql
:r 02_programmability/40_procs_checkin_report.sql
:r 02_programmability/90_triggers.sql

PRINT N'== DEPLOY OPTIMIZED SCHEMA DONE (hay nap CSV bang fitlife_seed_18m/load.py hoac ./seed_18m.sh) ==';
GO
