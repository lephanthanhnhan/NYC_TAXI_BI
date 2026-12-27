/* =====================================================================
   04 – KIỂM TRA DDS SAU KHI NẠP (mở trong SSMS, bấm F5)
   A. Tình trạng nạp theo tệp tháng      B. Metadata của lần chạy gần nhất
   C. Bảng chiều                         D. Các KPI mẫu tính từ DDS (báo cáo GĐ2, mục 2)
   ===================================================================== */
USE Taxi_DDS;
SET NOCOUNT ON;

/* ---------- A. Các tệp đã nạp ----------------------------------------- */
SELECT source_file                                   AS tep,
       COUNT_BIG(*)                                  AS so_dong_fact,
       SUM(CAST(is_pickup_in_scope AS BIGINT))       AS K01,
       SUM(CAST(is_dropoff_in_scope AS BIGINT))      AS K06,
       SUM(CASE WHEN is_pickup_in_scope = 1 THEN total_amount END) AS K07,
       MIN(etl_run_id)                               AS etl_run_id
FROM dbo.FACT_TRIP
GROUP BY source_file
ORDER BY source_file;

SELECT data_flow_name, LSET, CET, s.status_name, last_run_id
FROM meta.data_flow d JOIN meta.status s ON s.status_id = d.status_id
ORDER BY data_flow_id;

/* ---------- B. Lần chạy gần nhất -------------------------------------- */
SELECT TOP 6 r.run_id, p.package_name, r.source_file, r.start_time, r.end_time, r.rows_read, r.rows_loaded,
       r.rows_rejected, r.rows_fixed, s.status_name, r.message
FROM meta.etl_run_log r
JOIN meta.package p ON p.package_id = r.package_id
JOIN meta.status s ON s.status_id = r.status_id
ORDER BY r.run_id DESC;

SELECT et.event_type_name, e.rule_id, e.rows_affected, s.status_name, e.message
FROM meta.event_log e
JOIN meta.event_type et ON et.event_type_id = e.event_type_id
JOIN meta.status s ON s.status_id = e.status_id
WHERE e.run_id = (SELECT MAX(run_id) FROM meta.etl_run_log WHERE package_id = 2)
  AND et.event_type_name IN ('DQ_REJECT', 'DQ_FIX', 'RECONCILE', 'RUN_END')
ORDER BY e.event_id;

/* ---------- C. Bảng chiều --------------------------------------------- */
SELECT 'DIM_DATE' AS bang, COUNT(*) AS so_dong FROM dbo.DIM_DATE
UNION ALL SELECT 'DIM_HOUR', COUNT(*) FROM dbo.DIM_HOUR
UNION ALL SELECT 'DIM_LOCATION', COUNT(*) FROM dbo.DIM_LOCATION
UNION ALL SELECT 'DIM_VENDOR', COUNT(*) FROM dbo.DIM_VENDOR
UNION ALL SELECT 'DIM_RATE_CODE', COUNT(*) FROM dbo.DIM_RATE_CODE
UNION ALL SELECT 'DIM_PAYMENT_TYPE', COUNT(*) FROM dbo.DIM_PAYMENT_TYPE
UNION ALL SELECT 'DIM_PASSENGER', COUNT(*) FROM dbo.DIM_PASSENGER
UNION ALL SELECT 'DIM_DISTANCE_BAND', COUNT(*) FROM dbo.DIM_DISTANCE_BAND
UNION ALL SELECT 'FACT_ZONE_HOURLY', COUNT(*) FROM dbo.FACT_ZONE_HOURLY;

SELECT location_id, zone_label, borough, service_zone, borough_group, has_boundary, is_airport
FROM dbo.DIM_LOCATION WHERE location_id IN (-1, 1, 56, 57, 132, 138, 264, 265) ORDER BY location_id;

/* ---------- D. KPI mẫu ------------------------------------------------- */
-- B01 / B02: số chuyến, hành khách, doanh thu theo tháng (roll-up ngày -> tháng qua DIM_DATE)
SELECT d.year_month, SUM(CAST(f.is_pickup_in_scope AS BIGINT)) AS K01,
       SUM(CASE WHEN f.is_passenger_recorded = 1 THEN f.passenger_count END) AS K02,
       SUM(CASE WHEN f.is_pickup_in_scope = 1 THEN f.total_amount END) AS K07,
       CAST(SUM(CASE WHEN f.is_pickup_in_scope = 1 THEN f.total_amount END)
            / NULLIF(SUM(CAST(f.is_pickup_in_scope AS BIGINT)), 0) AS DECIMAL(10,2)) AS K08
FROM dbo.FACT_TRIP f JOIN dbo.DIM_DATE d ON d.date_key = f.pickup_date_key
WHERE f.is_pickup_in_scope = 1
GROUP BY d.year_month ORDER BY d.year_month;

-- B07: Top 10 tuyến (đón -> trả)
SELECT TOP 10 pu.zone_label AS zone_don, dl.zone_label AS zone_tra, COUNT_BIG(*) AS so_chuyen
FROM dbo.FACT_TRIP f
JOIN dbo.DIM_LOCATION pu ON pu.location_key = f.pu_location_key
JOIN dbo.DIM_LOCATION dl ON dl.location_key = f.do_location_key
WHERE f.is_pickup_in_scope = 1
GROUP BY pu.zone_label, dl.zone_label
ORDER BY so_chuyen DESC;

-- A01: tốc độ trung bình (K11) và tỷ lệ tip (K12, Ratio of Sums) theo rate code
SELECT r.rate_code_id, r.rate_code_name,
       SUM(CAST(f.is_k11_eligible AS INT)) AS k13_k11,
       CAST(AVG(CASE WHEN f.is_k11_eligible = 1 THEN f.trip_speed_mph END) AS DECIMAL(6,2)) AS K11_mph,
       SUM(CAST(f.is_k12_eligible AS INT)) AS k13_k12,
       CAST(100.0 * SUM(CASE WHEN f.is_k12_eligible = 1 THEN f.tip_amount END)
            / NULLIF(SUM(CASE WHEN f.is_k12_eligible = 1 THEN f.fare_amount END), 0) AS DECIMAL(6,2)) AS K12_pct
FROM dbo.FACT_TRIP f JOIN dbo.DIM_RATE_CODE r ON r.rate_code_key = f.rate_code_key
GROUP BY r.rate_code_id, r.rate_code_name ORDER BY r.rate_code_id;

-- A05b: lượt đón / trả theo giờ trong ngày, đọc từ Periodic Snapshot (không quét FACT_TRIP)
SELECT h.hour_label, h.day_period, SUM(z.pickup_count) AS K05, SUM(z.dropoff_count) AS K06,
       CAST(SUM(z.k11_speed_sum) / NULLIF(SUM(z.k11_count), 0) AS DECIMAL(6,2)) AS K11_mph
FROM dbo.FACT_ZONE_HOURLY z JOIN dbo.DIM_HOUR h ON h.hour_key = z.hour_key
GROUP BY h.hour_key, h.hour_label, h.day_period ORDER BY h.hour_key;
