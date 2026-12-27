"""
BLOCK 2 – LOAD: nạp vào vùng Stage (package 1 source_to_stage).

  DF01 load_stg_trip : TRUNCATE stg_trip rồi nạp tệp tháng vừa đọc (19 cột + 4 cột kiểm toán).
                       CET = ngày đầu tháng kế tiếp -> thành công thì LSET = CET.
  DF02 load_stg_zone : nạp lại toàn bộ Taxi Zone Lookup (CSV) và bảng thuộc tính DBF của Taxi Zone Boundary.

Metadata: etl_run_log (Running -> Success/Failed), RUN_START / FLOW_START / FLOW_END / RUN_END.
"""
import io
import struct
import zipfile
from datetime import datetime
from pathlib import Path

import pandas as pd
import pyodbc

from mage_taxi.utils import etl_metadata as meta
from mage_taxi.utils.stage_helpers import AUDIT_COLUMNS, RAW_DIR, TRIP_COLUMNS, connect, month_after

if 'data_exporter' not in globals():
    from mage_ai.data_preparation.decorators import data_exporter
if 'test' not in globals():
    from mage_ai.data_preparation.decorators import test

PACKAGE_ID = 1
DF_TRIP, DF_ZONE = 1, 2
BATCH = 50_000

_INT = (pyodbc.SQL_INTEGER, 0, 0)
_DT = (pyodbc.SQL_TYPE_TIMESTAMP, 27, 7)
_FLT = (pyodbc.SQL_DOUBLE, 0, 0)
TRIP_SIZES = [_INT, _DT, _DT, _INT, _FLT, _INT, (pyodbc.SQL_WVARCHAR, 5, 0), _INT, _INT, _INT,
              _FLT, _FLT, _FLT, _FLT, _FLT, _FLT, _FLT, _FLT, _FLT,
              (pyodbc.SQL_VARCHAR, 7, 0), _INT, _INT, _DT]


def _rows(frame: pd.DataFrame):
    """DataFrame -> list tuple; NA/NaN/NaT -> None để pyodbc ghi NULL."""
    return frame.astype(object).where(frame.notna(), None).values.tolist()


def _read_dbf(raw: bytes) -> pd.DataFrame:
    """Đọc bảng thuộc tính dBASE (.dbf) của ESRI Shapefile – không cần thư viện ngoài."""
    n_rec, hdr_len, rec_len = struct.unpack('<IHH', raw[4:12])
    fields, pos = [], 32
    while raw[pos] != 0x0D:
        name = raw[pos:pos + 11].split(b'\x00')[0].decode('ascii')
        fields.append((name, chr(raw[pos + 11]), raw[pos + 16]))
        pos += 32
    rows = []
    for i in range(n_rec):
        rec = raw[hdr_len + i * rec_len: hdr_len + (i + 1) * rec_len]
        if rec[:1] == b'*':                      # bản ghi đã xóa
            continue
        off, row = 1, {}
        for name, typ, length in fields:
            val = rec[off:off + length].decode('utf-8', errors='replace').strip()
            off += length
            row[name] = (float(val) if val else None) if typ in 'NF' else val
        rows.append(row)
    return pd.DataFrame(rows)


def load_zones(cur, run_id, now) -> int:
    lookup = pd.read_csv(Path(RAW_DIR) / 'taxi_zone_lookup.csv', keep_default_na=False, dtype=str)
    with zipfile.ZipFile(Path(RAW_DIR) / 'taxi_zones.zip') as z:
        dbf_name = next(n for n in z.namelist() if n.lower().endswith('.dbf'))
        boundary = _read_dbf(z.read(dbf_name))
    cur.execute('TRUNCATE TABLE dbo.stg_zone')
    cur.execute('TRUNCATE TABLE dbo.stg_zone_boundary')
    cur.fast_executemany = False
    cur.executemany(
        'INSERT INTO dbo.stg_zone (LocationID, Borough, Zone, service_zone, source_file, etl_run_id, load_timestamp) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        [(int(r.LocationID), r.Borough, r.Zone, r.service_zone, 'taxi_zone_lookup.csv', run_id, now)
         for r in lookup.itertuples()])
    cur.executemany(
        'INSERT INTO dbo.stg_zone_boundary (OBJECTID, Shape_Leng, Shape_Area, zone, LocationID, borough, '
        'source_file, etl_run_id, load_timestamp) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [(int(r['OBJECTID']), r['Shape_Leng'], r['Shape_Area'], r['zone'],
          None if r['LocationID'] is None else int(r['LocationID']), r['borough'], dbf_name, run_id, now)
         for _, r in boundary.iterrows()])
    return len(lookup) + len(boundary)


@data_exporter
def export_data(df: pd.DataFrame, *args, **kwargs) -> dict:
    month = df['source_file'].iloc[0]
    run_id, cet = meta.start_run(PACKAGE_ID, month, len(df))
    print(f'etl_run_id = {run_id}, tháng {month}')
    flow = DF_TRIP
    try:
        # ---------- DF01: stg_trip
        meta.flow_start(run_id, DF_TRIP, month_after(month))       # CET = ranh giới cuối của lô (đầu tháng kế tiếp)
        now = datetime.now().replace(microsecond=0)
        out = df.copy()
        out['etl_run_id'] = run_id
        out['load_timestamp'] = now
        cols = TRIP_COLUMNS + AUDIT_COLUMNS
        out = out[cols]
        sql = f'INSERT INTO dbo.stg_trip ({", ".join(f"[{c}]" for c in cols)}) VALUES ({", ".join("?" * len(cols))})'
        with connect('SQL_DB_STAGE') as conn:
            cur = conn.cursor()
            cur.execute('TRUNCATE TABLE dbo.stg_trip')
            cur.fast_executemany = True
            cur.setinputsizes(TRIP_SIZES)
            for i in range(0, len(out), BATCH):
                cur.executemany(sql, _rows(out.iloc[i:i + BATCH]))
                if (i // BATCH) % 10 == 0:
                    print(f'  đã nạp {min(i + BATCH, len(out)):,} / {len(out):,} dòng', flush=True)
            conn.commit()
            loaded = cur.execute('SELECT COUNT(*) FROM dbo.stg_trip').fetchone()[0]
        ok = loaded == len(df)
        msg = f'Đọc {len(df):,}, nạp {loaded:,} dòng tệp {month} vào stg_trip'
        meta.flow_end(run_id, DF_TRIP, ok, rows=loaded, message=msg)
        if not ok:
            raise RuntimeError(msg)

        # ---------- DF02: stg_zone, stg_zone_boundary
        flow = DF_ZONE
        meta.flow_start(run_id, DF_ZONE, cet)
        with connect('SQL_DB_STAGE') as conn:
            cur = conn.cursor()
            n_zone = load_zones(cur, run_id, now)
            conn.commit()
        meta.flow_end(run_id, DF_ZONE, True, rows=n_zone, message=f'Lookup + Boundary: {n_zone} dòng')

        meta.end_run(run_id, True, rows_read=len(df), rows_loaded=loaded, rows_rejected=0, rows_fixed=0,
                     message=msg)
        print(f'Hoàn tất: {msg}; zone {n_zone} dòng')
        return {'run_id': run_id, 'month': month, 'rows_read': len(df), 'rows_loaded': loaded, 'status': 'Success'}
    except Exception as e:
        meta.fail_run(run_id, e, data_flow_id=flow)
        raise


@test
def test_output(output, *args) -> None:
    assert output['status'] == 'Success'
    assert output['rows_loaded'] == output['rows_read']
