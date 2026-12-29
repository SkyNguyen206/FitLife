#!/usr/bin/env node
/**
 * Nạp CSV từ fitlife_seed_18m vào SQL Server bằng driver mssql/tedious của app/
 * (dùng thay thế khi máy host chưa cài pyodbc / ODBC Driver 18 for SQL Server).
 *
 *   NODE_PATH=../../../app/node_modules node load_mssql.js out
 */
const fs = require("fs");
const path = require("path");
const readline = require("readline");

let sql;
try {
  sql = require("mssql");
} catch {
  sql = require(path.resolve(__dirname, "../../../app/node_modules/mssql"));
}

const args = process.argv.slice(2);
if (!args.length || args[0] === "-h" || args[0] === "--help") {
  console.log("Usage: node load_mssql.js <folder> [--server localhost,1433] [--db FitLifeHub] [--user sa] [--close-before 2026-06-01]");
  process.exit(args.length ? 0 : 1);
}

const folder = args[0];
let serverArg = "localhost,1433";
let dbName = "FitLifeHub";
let user = "sa";
let closeBefore = "2026-06-01";
for (let i = 1; i < args.length; i++) {
  if (args[i] === "--server") serverArg = args[++i];
  else if (args[i] === "--db") dbName = args[++i];
  else if (args[i] === "--user") user = args[++i];
  else if (args[i] === "--close-before") closeBefore = args[++i];
}

const [serverHost, portStr] = serverArg.split(",");
const port = parseInt(portStr || "1433", 10);
const password = process.env.MSSQL_PWD || process.env.MSSQL_SA_PASSWORD;
if (!password) {
  console.error("Thiếu biến môi trường MSSQL_PWD hoặc MSSQL_SA_PASSWORD.");
  process.exit(1);
}

const ORDER = `ChiNhanh TienIch ChiNhanh_TienIch NhanVien HLV LeTan NhanVienBanHang QuanLyChiNhanh LichSuCongTac
MucHoaHongPT KyHoaHong HangThanhVien GoiDichVu SanPham TonKho ThietBi HoiVien HoaDon ChiTietHoaDon
ChiTietHoaDonSP ChiTietHoaDonGoi GoiDaMua LichSuDiem LichSuHang CheckIn LichHenPT DanhGiaHLV HoaHongPT`.trim().split(/\s+/);

function parseCsvLine(line) {
  const out = [];
  let cur = "";
  let inQ = false;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    if (inQ) {
      if (ch === '"' && line[i + 1] === '"') { cur += '"'; i++; }
      else if (ch === '"') inQ = false;
      else cur += ch;
    } else {
      if (ch === '"') inQ = true;
      else if (ch === ",") { out.push(cur); cur = ""; }
      else if (ch !== "\r") cur += ch;
    }
  }
  out.push(cur);
  return out;
}

function sqlLit(val, typeName, colName) {
  if (val === "") return "NULL";
  if (colName === "MaThietBi") return `N'TB${String(parseInt(val, 10)).padStart(5, "0")}'`;
  if (["int", "smallint", "tinyint", "bigint", "decimal", "numeric", "money"].includes(typeName)) return val;
  if (["datetime", "datetime2", "smalldatetime"].includes(typeName)) {
    return `N'${val.length === 10 ? val + "T00:00:00" : val}'`;
  }
  return `N'${val.replace(/'/g, "''")}'`;
}

function bulkColSpec(colMeta) {
  const t = colMeta.ty;
  const opts = { nullable: Boolean(colMeta.is_nullable) };
  if (t === "int") return [sql.Int, opts];
  if (t === "bigint") return [sql.BigInt, opts];
  if (t === "smallint") return [sql.SmallInt, opts];
  if (t === "tinyint") return [sql.TinyInt, opts];
  if (t === "date") return [sql.Date, opts];
  if (t === "datetime2") return [sql.DateTime2(colMeta.scale), opts];
  if (t === "datetime") return [sql.DateTime, opts];
  if (t === "varchar") return [sql.VarChar(colMeta.max_length === -1 ? sql.MAX : colMeta.max_length), opts];
  if (t === "nvarchar") return [sql.NVarChar(colMeta.max_length === -1 ? sql.MAX : colMeta.max_length / 2), opts];
  return [sql.NVarChar(sql.MAX), opts];
}

function bulkVal(val, colMeta, colName) {
  if (val === "") return null;
  if (colName === "MaThietBi") return `TB${String(parseInt(val, 10)).padStart(5, "0")}`;
  const t = colMeta.ty;
  if (t === "int" || t === "smallint" || t === "tinyint") return parseInt(val, 10);
  if (t === "bigint") return String(val);
  if (t === "date") return new Date(val + "T00:00:00Z");
  if (t === "datetime2" || t === "datetime") return new Date((val.length === 10 ? val + "T00:00:00" : val) + "Z");
  return val;
}

async function loadBulk(pool, table, filePath, cols, meta) {
  const makeTable = () => {
    const tbl = new sql.Table(`dbo.${table}`);
    tbl.create = false;
    for (const c of cols) {
      const [typeFn, opts] = bulkColSpec(meta[c]);
      tbl.columns.add(c, typeFn, opts);
    }
    return tbl;
  };
  let tbl = makeTable();
  let total = 0;
  let first = true;
  const rl = readline.createInterface({ input: fs.createReadStream(filePath, { encoding: "utf8" }), crlfDelay: Infinity });
  for await (const line of rl) {
    if (!line) continue;
    if (first) { first = false; continue; }
    const vals = parseCsvLine(line);
    tbl.rows.add(...cols.map((c, idx) => bulkVal(vals[idx], meta[c], c)));
    if (tbl.rows.length >= 25000) {
      await pool.request().bulk(tbl, { checkConstraints: true, fireTriggers: true, keepNulls: true });
      total += tbl.rows.length;
      process.stdout.write(`\r${table.padEnd(18)} ${total.toLocaleString()}`);
      tbl = makeTable();
    }
  }
  if (tbl.rows.length > 0) {
    await pool.request().bulk(tbl, { checkConstraints: true, fireTriggers: true, keepNulls: true });
    total += tbl.rows.length;
  }
  console.log(`\r${table.padEnd(18)} ${total.toLocaleString()}`);
}

async function loadInsert(pool, table, filePath, cols, meta, hasIdentity) {
  const ROW_PER_INSERT = 500;
  const STMTS_PER_BATCH = 20;
  const rl = readline.createInterface({ input: fs.createReadStream(filePath, { encoding: "utf8" }), crlfDelay: Infinity });
  let first = true;
  let rowBuf = [];
  let stmts = [];
  let total = 0;
  let identityOpened = false;

  const flushStmts = async (closing) => {
    if (!stmts.length && !(closing && identityOpened)) return;
    const prefix = hasIdentity && !identityOpened ? `SET IDENTITY_INSERT dbo.[${table}] ON;\n` : "";
    if (hasIdentity && !identityOpened) identityOpened = true;
    const suffix = closing && identityOpened ? `\nSET IDENTITY_INSERT dbo.[${table}] OFF;` : "";
    await pool.request().batch(prefix + stmts.join("\n") + suffix);
    stmts = [];
  };

  for await (const line of rl) {
    if (!line) continue;
    if (first) { first = false; continue; }
    const vals = parseCsvLine(line);
    rowBuf.push("(" + cols.map((c, idx) => sqlLit(vals[idx], meta[c].ty, c)).join(",") + ")");
    total++;
    if (rowBuf.length >= ROW_PER_INSERT) {
      stmts.push(`INSERT dbo.[${table}] (${cols.join(",")}) VALUES ${rowBuf.join(",")};`);
      rowBuf = [];
      if (stmts.length >= STMTS_PER_BATCH) {
        await flushStmts(false);
        process.stdout.write(`\r${table.padEnd(18)} ${total.toLocaleString()}`);
      }
    }
  }
  if (rowBuf.length > 0) {
    stmts.push(`INSERT dbo.[${table}] (${cols.join(",")}) VALUES ${rowBuf.join(",")};`);
  }
  if (stmts.length > 0 || identityOpened) {
    await flushStmts(true);
  }
  console.log(`\r${table.padEnd(18)} ${total.toLocaleString()}`);
}

(async () => {
  const pool = await sql.connect({
    server: serverHost,
    port,
    database: dbName,
    user,
    password,
    options: { encrypt: false, trustServerCertificate: true, useUTC: true, enableArithAbort: true },
    requestTimeout: 300000,
  });

  const busy = [];
  for (const t of ORDER) {
    const r = await pool.request().query(`SELECT TOP (1) 1 AS x FROM dbo.[${t}]`);
    if (r.recordset.length > 0) busy.push(t);
  }
  if (busy.length > 0) {
    console.error(`DB chưa trống (${busy.join(", ")}). Reset rồi deploy lại, không chạy seed cũ.`);
    process.exit(1);
  }

  for (const table of ORDER) {
    const metaRes = await pool.request().input("t", sql.NVarChar, `dbo.${table}`).query(
      "SELECT c.name, TYPE_NAME(c.system_type_id) AS ty, c.is_identity, c.is_nullable, c.max_length, c.scale FROM sys.columns c WHERE c.object_id = OBJECT_ID(@t)"
    );
    const meta = Object.fromEntries(metaRes.recordset.map((r) => [r.name, r]));
    const filePath = path.join(folder, `${table}.csv`);
    const firstLine = fs.readFileSync(filePath, "utf8").split("\n", 1)[0];
    const cols = parseCsvLine(firstLine);
    const missing = cols.filter((c) => !meta[c]);
    if (missing.length > 0) {
      console.error(`${table}: DDL thiếu cột ${missing.join(", ")}`);
      process.exit(1);
    }
    const hasIdentity = cols.some((c) => meta[c].is_identity);
    if (!hasIdentity && ["CheckIn", "DanhGiaHLV"].includes(table)) {
      await loadBulk(pool, table, filePath, cols, meta);
    } else {
      await loadInsert(pool, table, filePath, cols, meta, hasIdentity);
    }
  }

  await pool.request().input("d", sql.Date, new Date(closeBefore + "T00:00:00Z")).query(
    "UPDATE dbo.KyHoaHong SET TrangThai = N'Đã chốt' WHERE DATEFROMPARTS(Nam, Thang, 1) < @d"
  );
  for (const proc of ["dbo.usp_TongHop_DoanhThu", "dbo.usp_Job_TongHopLapDay"]) {
    const chk = await pool.request().input("p", sql.NVarChar, proc).query("SELECT OBJECT_ID(@p, 'P') AS id");
    if (chk.recordset[0].id != null) {
      console.log(`Đang chạy ${proc}...`);
      await pool.request().query(`EXEC ${proc}`);
    }
  }
  console.log("Xong. Nên chạy EXEC sp_updatestats; trước khi benchmark.");
  await pool.close();
})().catch((err) => {
  console.error(err);
  process.exit(1);
});
