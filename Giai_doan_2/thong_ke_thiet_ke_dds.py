"""Giai đoạn 2 – số liệu phục vụ thiết kế DDS (NYC Yellow Taxi 2023–2024).

Đọc trực tiếp 24 tệp PARQUET bằng DuckDB (pip install duckdb), áp dụng các quy tắc
làm sạch R01 – R12 của báo cáo Giai đoạn 2 và ghi kết quả ra ket_qua_gd2.json.

Chạy:  python thong_ke_thiet_ke_dds.py ../data/raw ket_qua_gd2.json

Cách tính: tập "kr" = mọi bản ghi có thời điểm đón trong 2023–2024 (sau R01).
Bản ghi trùng (R02) chỉ có vài dòng nên được tìm theo từng tệp, lưu vào bảng "dx"
(mỗi bản sao thừa là một dòng); số liệu cuối = số liệu trên kr − số liệu trên dx.
"""
import glob, json, os, sys, time
import duckdb

raw = sys.argv[1] if len(sys.argv) > 1 else "../data/raw"
out = sys.argv[2] if len(sys.argv) > 2 else "ket_qua_gd2.json"
raw = os.path.abspath(raw).replace("\\", "/")
tmp = os.path.join(os.path.dirname(os.path.abspath(out)), "_duckdb_tmp").replace("\\", "/")

con = duckdb.connect()
con.execute(f"SET memory_limit='1GB'; SET threads=4; SET preserve_insertion_order=false; "
            f"SET temp_directory='{tmp}';")
t0 = time.time()
res = {}

COLS = ("VendorID, tpep_pickup_datetime, tpep_dropoff_datetime, passenger_count, trip_distance, "
        "RatecodeID, store_and_fwd_flag, PULocationID, DOLocationID, payment_type, fare_amount, "
        "extra, mta_tax, tip_amount, tolls_amount, improvement_surcharge, total_amount, "
        "congestion_surcharge, airport_fee")

def q(sql):
    return con.execute(sql).fetchall()

def one(sql):
    return q(sql)[0]

# ---------------------------------------------------------------- nguồn
# union_by_name gộp airport_fee / Airport_fee và thống nhất kiểu dữ liệu (schema drift, R03)
con.execute(f"""
CREATE VIEW src AS
SELECT {COLS}, regexp_extract(filename, '(\\d{{4}}-\\d{{2}})', 1) AS src_file
FROM read_parquet('{raw}/yellow_tripdata_*.parquet', union_by_name=true, filename=true)""")
con.execute(f"""CREATE TABLE zone AS SELECT * FROM read_csv('{raw}/taxi_zone_lookup.csv',
    header=true, all_varchar=true, nullstr='__none__')""")

R01 = ("(tpep_pickup_datetime < TIMESTAMP '2023-01-01' OR "
       "tpep_pickup_datetime >= TIMESTAMP '2025-01-01')")
con.execute(f"""CREATE VIEW kr AS SELECT *,
    date_diff('second', tpep_pickup_datetime, tpep_dropoff_datetime) AS dur_s
    FROM src WHERE NOT {R01}""")

# R02: trùng toàn bộ 19 thuộc tính trong cùng tệp -> mỗi bản sao thừa thành 1 dòng trong dx
con.execute(f"CREATE TABLE dx AS SELECT {COLS}, ''::VARCHAR src_file, 0::BIGINT dur_s FROM src LIMIT 0")
for f in sorted(glob.glob(os.path.join(raw, "yellow_tripdata_*.parquet"))):
    f = f.replace("\\", "/")
    ym = os.path.basename(f)[16:23]
    con.execute(f"""
    INSERT INTO dx
    SELECT {COLS}, '{ym}', date_diff('second', tpep_pickup_datetime, tpep_dropoff_datetime)
    FROM (SELECT {COLS}, count(*) c FROM read_parquet('{f}', union_by_name=true)
          GROUP BY ALL HAVING count(*) > 1) d, range(1, d.c::BIGINT) AS r(i)
    WHERE NOT {R01}""")

res["so_dong_nguon"] = one("SELECT count(*) FROM src")[0]
r01 = one(f"SELECT count(*) FROM src WHERE {R01}")[0]
r02 = one("SELECT count(*) FROM dx")[0]
n_kr = one("SELECT count(*) FROM kr")[0]
res["loai"] = {"R01_pickup_ngoai_2023_2024": r01, "R02_ban_ghi_trung": r02,
               "tong_bi_loai": r01 + r02, "so_dong_vao_fact": n_kr - r02}

def scalar(sql):
    """Chạy một truy vấn trả 1 dòng trên kr và dx, trả về hiệu kr − dx."""
    a, b = one(sql.format(v="kr")), one(sql.format(v="dx"))
    return [(x or 0) - (y or 0) for x, y in zip(a, b)]

def grouped(sql, nd=2):
    """Truy vấn GROUP BY cột đầu; trả về [(khóa, giá trị...)] = kr − dx theo khóa."""
    a = {row[0]: list(row[1:]) for row in q(sql.format(v="kr"))}
    for row in q(sql.format(v="dx")):
        a[row[0]] = [x - (y or 0) for x, y in zip(a[row[0]], row[1:])]
    return [[k] + [round(x, nd) if isinstance(x, float) else x for x in v] for k, v in a.items()]

r = scalar("""
SELECT
  count(*) FILTER (WHERE passenger_count IS NULL),
  count(*) FILTER (WHERE RatecodeID IS NULL),
  count(*) FILTER (WHERE store_and_fwd_flag IS NULL),
  count(*) FILTER (WHERE congestion_surcharge IS NULL OR airport_fee IS NULL),
  count(*) FILTER (WHERE passenger_count = 0),
  count(*) FILTER (WHERE dur_s <= 0 OR dur_s > 86400),
  count(*) FILTER (WHERE trip_distance = 0 OR trip_distance > 100),
  count(*) FILTER (WHERE fare_amount < 0 OR total_amount < 0),
  count(*) FILTER (WHERE PULocationID IN (264,265) OR DOLocationID IN (264,265)),
  count(*) FILTER (WHERE dur_s > 0 AND dur_s <= 86400 AND trip_distance > 0 AND trip_distance <= 100),
  count(*) FILTER (WHERE tpep_dropoff_datetime >= TIMESTAMP '2025-01-01'),
  count(*) FILTER (WHERE tpep_dropoff_datetime <  TIMESTAMP '2023-01-01'),
  count(*) FILTER (WHERE abs(total_amount - (fare_amount + extra + mta_tax + tip_amount + tolls_amount
        + improvement_surcharge + coalesce(congestion_surcharge,0) + coalesce(airport_fee,0))) > 0.01),
  count(*) FILTER (WHERE payment_type = 0),
  count(*) FILTER (WHERE payment_type = 0 AND passenger_count IS NULL),
  count(*) FILTER (WHERE total_amount < 0),
  count(*) FILTER (WHERE fare_amount < 0)
FROM {v}""")
keys = ["R04_passenger_null", "R05_ratecode_null", "R06_store_fwd_null", "R07_phu_phi_null",
        "R08_passenger_bang_0", "R09_thoi_luong_khong_hop_le", "R10_khoang_cach_khong_hop_le",
        "R11_tien_am", "R12_ma_264_265", "chuyen_hop_le_tinh_toc_do", "dropoff_sau_2024",
        "dropoff_truoc_2023", "total_lech_tong_thanh_phan", "payment_0", "payment_0_va_passenger_null",
        "total_amount_am", "fare_amount_am"]
res["sua_va_gan_co"] = dict(zip(keys, r))

# bản ghi total âm có bản ghi dương "đối ứng" (cùng vendor, thời điểm đón/trả, khu vực, total = −total)
r = one("""
WITH neg AS (SELECT VendorID, tpep_pickup_datetime p, tpep_dropoff_datetime d, PULocationID pu,
                    DOLocationID do_, total_amount tot, payment_type pt FROM kr WHERE total_amount < 0),
pos AS (SELECT DISTINCT kr.VendorID, kr.tpep_pickup_datetime p, kr.tpep_dropoff_datetime d,
               kr.PULocationID pu, kr.DOLocationID do_, kr.total_amount tot
        FROM kr SEMI JOIN neg ON kr.VendorID = neg.VendorID AND kr.tpep_pickup_datetime = neg.p
             AND kr.PULocationID = neg.pu
        WHERE kr.total_amount > 0)
SELECT count(*), count(pos.tot), round(sum(neg.tot), 2), count(*) FILTER (WHERE pt IN (3,4)),
       count(pos.tot) FILTER (WHERE pt IN (3,4)), count(*) FILTER (WHERE pt = 2)
FROM neg LEFT JOIN pos ON pos.VendorID = neg.VendorID AND pos.p = neg.p AND pos.d = neg.d
     AND pos.pu = neg.pu AND pos.do_ = neg.do_ AND pos.tot = -neg.tot""")
res["total_am"] = {"so_dong": r[0], "co_dong_doi_ung": r[1], "tong_total_am": r[2],
                   "payment_3_4": r[3], "payment_3_4_co_doi_ung": r[4], "payment_2": r[5],
                   "ghi_chu": "tính trên kr; dx không có dòng total âm nếu dx_total_am = 0",
                   "dx_total_am": one("SELECT count(*) FROM dx WHERE total_amount < 0")[0]}

# ---------------------------------------------------------------- bảng chiều
res["chieu"] = {
    "ngay_co_chuyen": one("SELECT count(DISTINCT CAST(tpep_pickup_datetime AS DATE)) FROM kr")[0],
    "zone_lookup": one("SELECT count(*) FROM zone")[0],
    "zone_dung_lam_pickup": one("SELECT count(DISTINCT PULocationID) FROM kr")[0],
    "zone_dung_lam_dropoff": one("SELECT count(DISTINCT DOLocationID) FROM kr")[0],
    "zone_khong_xuat_hien": q("""SELECT LocationID, Zone FROM zone WHERE CAST(LocationID AS INT) NOT IN
        (SELECT PULocationID FROM kr UNION SELECT DOLocationID FROM kr)"""),
    "borough": q("SELECT Borough, count(*) FROM zone GROUP BY 1 ORDER BY 2 DESC"),
    "service_zone": q("SELECT service_zone, count(*) FROM zone GROUP BY 1 ORDER BY 2 DESC"),
    "zone_trung_ten": q("SELECT Zone, count(*), string_agg(LocationID, ',') FROM zone GROUP BY 1 HAVING count(*) > 1"),
    "san_bay": q("SELECT LocationID, Borough, Zone, service_zone FROM zone WHERE service_zone IN ('Airports','EWR') OR Zone ILIKE '%airport%'"),
    "tuyen_pu_do": one("SELECT count(*) FROM (SELECT DISTINCT PULocationID, DOLocationID FROM kr)")[0],
}
res["chieu"]["vendor"] = grouped("SELECT VendorID, count(*) FROM {v} GROUP BY 1 ORDER BY 1")
res["chieu"]["ratecode"] = grouped("SELECT coalesce(CAST(RatecodeID AS INT)::VARCHAR, 'NULL'), count(*) FROM {v} GROUP BY 1 ORDER BY 1")
res["chieu"]["payment_type"] = grouped("SELECT payment_type, count(*) FROM {v} GROUP BY 1 ORDER BY 1")
res["chieu"]["store_fwd"] = grouped("SELECT coalesce(store_and_fwd_flag, 'NULL'), count(*) FROM {v} GROUP BY 1 ORDER BY 1")

res["nhom_hanh_khach"] = grouped("""
SELECT CASE WHEN passenger_count IS NULL THEN '5 Không xác định'
            WHEN passenger_count = 0 THEN '4 0 hành khách'
            WHEN passenger_count = 1 THEN '1 1 hành khách'
            WHEN passenger_count <= 4 THEN '2 2 – 4 hành khách'
            ELSE '3 Từ 5 hành khách' END g, count(*) FROM {v} GROUP BY 1 ORDER BY 1""")
res["nhom_khoang_cach"] = grouped("""
SELECT CASE WHEN trip_distance = 0 OR trip_distance > 100 THEN '9 Không hợp lệ'
            WHEN trip_distance < 1 THEN '1 Dưới 1 dặm'
            WHEN trip_distance < 3 THEN '2 1 – dưới 3 dặm'
            WHEN trip_distance < 5 THEN '3 3 – dưới 5 dặm'
            WHEN trip_distance < 10 THEN '4 5 – dưới 10 dặm'
            WHEN trip_distance < 20 THEN '5 10 – dưới 20 dặm'
            ELSE '6 20 – 100 dặm' END g, count(*) FROM {v} GROUP BY 1 ORDER BY 1""")
res["gio_don"] = grouped("SELECT hour(tpep_pickup_datetime) h, count(*) FROM {v} GROUP BY 1 ORDER BY 1")

# ---------------------------------------------------------------- Periodic Snapshot: ngày × zone đón
res["snapshot_ngay_zone"] = one("""
SELECT count(*) FROM (SELECT DISTINCT CAST(tpep_pickup_datetime AS DATE), PULocationID FROM kr)""")[0]

# ---------------------------------------------------------------- số liệu đối soát
res["doi_soat_nam"] = grouped("""
SELECT year(tpep_pickup_datetime) y, count(*), sum(total_amount), sum(fare_amount), sum(tip_amount),
       sum(trip_distance), sum(passenger_count) FROM {v} GROUP BY 1 ORDER BY 1""")
res["doi_soat_thang"] = grouped("""
SELECT strftime(tpep_pickup_datetime, '%Y-%m') m, count(*), sum(total_amount), sum(fare_amount),
       sum(tip_amount) FROM {v} GROUP BY 1 ORDER BY 1""")
res["doi_soat_tong"] = scalar("""
SELECT count(*), sum(total_amount), sum(fare_amount), sum(tip_amount), sum(trip_distance),
       sum(passenger_count), sum(dur_s) FILTER (WHERE dur_s > 0 AND dur_s <= 86400) FROM {v}""")
res["doi_soat_tong"] = [round(x, 2) if isinstance(x, float) else x for x in res["doi_soat_tong"]]
res["ban_ghi_trung"] = q("SELECT src_file, count(*) FROM dx GROUP BY 1 ORDER BY 1")

res["thoi_gian_chay_giay"] = round(time.time() - t0, 1)
json.dump(res, open(out, "w", encoding="utf-8"), ensure_ascii=False, indent=1, default=str)
print("done", res["thoi_gian_chay_giay"], "s")
