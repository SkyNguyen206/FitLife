/*
  FitLife Hub - DEPLOY OPTIMIZED (DA TOI UU, SAN SANG CHAY APP DEMO)
  Muc dich: tao CSDL da toi uu (partition + index) va nap day du du lieu.
  - RESET DB + schema Ch2 + partition/index toi uu + programmability + seed day du.

  Chay:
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

PRINT N'== [3] SEED (full) ==';
:r 03_seed/01_seed_catalog.sql
:r 03_seed/02_seed_master.sql
:r 03_seed/03_seed_transactions.sql
:r 03_seed/04_seed_checkin_bulk.sql
:r 03_seed/05_seed_roles_hr_pt.sql

USE FitLifeHub;
GO
EXEC dbo.usp_TongHop_DoanhThu;
EXEC dbo.usp_Job_TongHopLapDay;
GO
  
PRINT N'== DEPLOY OPTIMIZED DONE ==';
GO
