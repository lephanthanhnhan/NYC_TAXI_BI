"""Số liệu mong đợi theo từng tệp tháng – dùng cho bước đối soát (reconcile_dds) của pipeline stage_to_dds.

Tính độc lập với SQL Server: đọc thẳng 24 tệp PARQUET bằng DuckDB, áp dụng đúng định nghĩa của
báo cáo Giai đoạn 2 (mục 2.2, 3.2, 3.4) và quy tắc R01 – R14 (sql/03_create_metadata_tables.sql).

Chạy:  python ket_qua_theo_tep.py ../data/raw ket_qua_theo_tep.json      (cần: pip install duckdb)
"""
import glob, json, os, sys, time
import duckdb

raw = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else '../data/raw').replace('\\', '/')
out = sys.argv[2] if len(sys.argv) > 2 else 'ket_qua_theo_tep.json'
con = duckdb.connect()
con.execute("SET memory_limit='1GB'; SET threads=2; SET enable_progress_bar=false")

SQL = """
WITH s AS (
  SELECT *,
    CAST(total_amount AS DECIMAL(10,2)) - (CAST(fare_amount AS DECIMAL(10,2)) + CAST(extra AS DECIMAL(10,2))
      + CAST(mta_tax AS DECIMAL(10,2)) + CAST(tip_amount AS DECIMAL(10,2)) + CAST(tolls_amount AS DECIMAL(10,2))
      + CAST(improvement_surcharge AS DECIMAL(10,2)) + coalesce(CAST(congestion_surcharge AS DECIMAL(10,2)), 0)
      + coalesce(CAST(airport_fee AS DECIMAL(10,2)), 0)) AS gap,
    date_diff('second', tpep_pickup_datetime, tpep_dropoff_datetime) AS sec,
    (tpep_pickup_datetime >= TIMESTAMP '2023-01-01' AND tpep_pickup_datetime < TIMESTAMP '2025-01-01') AS t,
    (tpep_dropoff_datetime >= tpep_pickup_datetime AND tpep_dropoff_datetime >= TIMESTAMP '2023-01-01'
       AND tpep_dropoff_datetime < TIMESTAMP '2025-01-01') AS dsc
  FROM read_parquet('{f}', union_by_name=true)
),
k AS (SELECT * FROM s WHERE t OR dsc)
SELECT
  (SELECT count(*) FROM s)                                                     AS rows_read,
  (SELECT count(*) FROM s WHERE NOT (t OR dsc))                                AS r01,
  count(*)                                                                     AS fact_rows,
  count(*) FILTER (WHERE t)                                                    AS k01,
  count(*) FILTER (WHERE dsc)                                                  AS k06,
  CAST(sum(CAST(total_amount AS DECIMAL(10,2))) FILTER (WHERE t) AS DOUBLE)    AS k07,
  CAST(sum(CAST(total_amount AS DECIMAL(10,2))) AS DOUBLE)                     AS total_amount_all,
  count(*) FILTER (WHERE t AND passenger_count IS NULL)                        AS k03,
  count(*) FILTER (WHERE t AND passenger_count IS NOT NULL AND passenger_count >= 0) AS k13_k02,
  count(*) FILTER (WHERE t AND trip_distance > 0 AND trip_distance <= 100)     AS k13_k09,
  count(*) FILTER (WHERE t AND sec > 0 AND sec <= 86400)                       AS k13_k10,
  count(*) FILTER (WHERE t AND trip_distance > 0 AND sec > 0 AND sec <= 86400
                         AND 3600.0 * trip_distance / sec <= 100)              AS k13_k11,
  count(*) FILTER (WHERE t AND payment_type = 1 AND fare_amount > 0 AND tip_amount >= 0) AS k13_k12,
  count(*) FILTER (WHERE passenger_count IS NULL)                              AS r04,
  count(*) FILTER (WHERE RatecodeID IS NULL)                                   AS r05,
  count(*) FILTER (WHERE CAST(tpep_dropoff_datetime AS DATE) NOT BETWEEN DATE '2022-12-31' AND DATE '2025-01-01'
                      OR tpep_dropoff_datetime IS NULL)                        AS r06,
  count(*) FILTER (WHERE congestion_surcharge IS NULL OR airport_fee IS NULL)  AS r07,
  count(*) FILTER (WHERE t AND NOT (sec > 0 AND sec <= 86400))                 AS r08,
  count(*) FILTER (WHERE t AND NOT (trip_distance > 0 AND trip_distance <= 100)) AS r09,
  count(*) FILTER (WHERE t AND trip_distance > 0 AND sec > 0 AND sec <= 86400
                         AND 3600.0 * trip_distance / sec > 100)               AS r10,
  count(*) FILTER (WHERE total_amount < 0)                                     AS r11,
  count(*) FILTER (WHERE PULocationID IN (264, 265) OR DOLocationID IN (264, 265)) AS r12,
  count(*) FILTER (WHERE gap <> 0)                                             AS r13,
  count(*) FILTER (WHERE tpep_dropoff_datetime < tpep_pickup_datetime)         AS r14,
  CAST(sum(gap) AS DOUBLE)                                                     AS amount_gap_sum
FROM k
"""

COLS = ('VendorID, tpep_pickup_datetime, tpep_dropoff_datetime, passenger_count, trip_distance, RatecodeID, '
        'store_and_fwd_flag, PULocationID, DOLocationID, payment_type, fare_amount, extra, mta_tax, tip_amount, '
        'tolls_amount, improvement_surcharge, total_amount, congestion_surcharge, airport_fee')
res, t0 = {}, time.time()
for f in sorted(glob.glob(os.path.join(raw, 'yellow_tripdata_*.parquet'))):
    f = f.replace('\\', '/')
    ym = os.path.basename(f)[16:23]
    cur = con.execute(SQL.format(f=f))
    cols = [d[0] for d in cur.description]
    row = dict(zip(cols, cur.fetchone()))
    # R02: số bản sao thừa (trùng toàn bộ 19 thuộc tính) trong phần được nạp
    row['r02'] = con.execute(f"""
        SELECT coalesce(sum(c - 1), 0) FROM (SELECT count(*) c FROM read_parquet('{f}', union_by_name=true)
        WHERE (tpep_pickup_datetime >= TIMESTAMP '2023-01-01' AND tpep_pickup_datetime < TIMESTAMP '2025-01-01')
           OR (tpep_dropoff_datetime >= tpep_pickup_datetime AND tpep_dropoff_datetime >= TIMESTAMP '2023-01-01'
               AND tpep_dropoff_datetime < TIMESTAMP '2025-01-01')
        GROUP BY {COLS} HAVING count(*) > 1)""").fetchone()[0]
    res[ym] = {k: (round(v, 2) if isinstance(v, float) else int(v)) for k, v in row.items()}
    print(ym, res[ym]['fact_rows'], res[ym]['k07'], flush=True)

tot = {k: round(sum(v[k] for v in res.values()), 2) for k in next(iter(res.values()))}
json.dump({'theo_tep': res, 'tong': tot, 'giay': round(time.time() - t0, 1)},
          open(out, 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
print('tong', tot)
