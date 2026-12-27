/* =====================================================================
   05 – LỚP DỮ LIỆU CHO POWER BI (schema bi trong Taxi_DDS)
   Chạy MỘT LẦN trong SSMS (F5) sau 03_create_metadata_tables.sql. Không cần chạy lại khi nạp thêm tháng:
   view luôn đọc dữ liệu hiện có của kho.

   Hai nguyên tắc:
   1. Chỉ hiển thị THÁNG ĐÃ NẠP TỆP. Một tệp tháng có thể chứa vài chuyến đón ở tháng khác
      (vd. tệp 2023-02 có 42 chuyến đón ngày 01/03/2023). Nếu không lọc, tháng 3 chưa nạp vẫn hiện
      "42 chuyến" và làm sai so sánh MoM. Tháng được coi là đã nạp khi tệp của tháng đó có trong FACT_TRIP
      (bi.loaded_month). Nạp thêm tệp -> tháng tự xuất hiện, kèm các chuyến lẻ của nó nằm ở tệp khác.
   2. Power BI không đọc 80 triệu dòng FACT_TRIP. FACT_TRIP được tổng hợp sẵn (tổng và số đếm, không lấy
      bình quân) để mọi KPI bình quân / tỷ lệ được tính lại đúng ở mọi mức (báo cáo GĐ2, mục 2.2):
        bi.fact_trip_month  : tháng đón × khu vực đón × vendor × rate code × thanh toán × số khách × quãng đường
        bi.fact_route_month : tháng đón × khu vực đón × khu vực trả (B07)
        bi.fact_zone_hourly : FACT_ZONE_HOURLY của các tháng đã nạp (ngày × giờ × khu vực, B04, B06, A05)
   ===================================================================== */
USE Taxi_DDS;
GO
IF SCHEMA_ID('bi') IS NULL EXEC ('CREATE SCHEMA bi');
GO

-- Tháng đã nạp tệp vào kho
CREATE OR ALTER VIEW bi.loaded_month AS
SELECT DISTINCT CAST(source_file AS CHAR(7)) AS year_month
FROM dbo.FACT_TRIP;
GO

-- Ngày thuộc các tháng đã nạp (trong phạm vi 2023 – 2024)
CREATE OR ALTER VIEW bi.dim_date AS
SELECT d.date_key, d.full_date, d.day_of_month, d.day_of_week, d.day_name, d.is_weekend, d.iso_week, d.iso_year,
       d.[month], d.month_name, d.year_month, d.[quarter], d.[year], d.is_holiday, d.holiday_name,
       d.[year] * 10000 + d.[month] * 100 + 1 AS month_key
FROM dbo.DIM_DATE d
JOIN bi.loaded_month l ON l.year_month = d.year_month
WHERE d.is_in_scope = 1;
GO

-- Tháng đã nạp: month_key = yyyymm01, month_index dùng cho so sánh MoM / YoY, days_in_month cho K22
CREATE OR ALTER VIEW bi.dim_month AS
SELECT MIN(month_key) AS month_key, year_month, [year], [month], month_name, [quarter],
       [year] * 12 + [month] AS month_index,
       COUNT(*) AS days_in_month
FROM bi.dim_date
GROUP BY year_month, [year], [month], month_name, [quarter];
GO

CREATE OR ALTER VIEW bi.fact_zone_hourly AS
SELECT z.date_key, z.hour_key, z.location_key, z.pickup_count, z.dropoff_count, z.total_amount_sum,
       z.passenger_sum, z.passenger_missing_count, z.k09_distance_sum, z.k09_count, z.k10_duration_sum, z.k10_count,
       z.k11_speed_sum, z.k11_count, z.k12_fare_sum, z.k12_tip_sum, z.k12_count
FROM dbo.FACT_ZONE_HOURLY z
JOIN bi.dim_date d ON d.date_key = z.date_key;
GO

-- Tập T (đón trong 2023 – 2024) của các tháng đã nạp, tổng hợp theo tháng đón
CREATE OR ALTER VIEW bi.fact_trip_month AS
SELECT
    (f.pickup_date_key / 100) * 100 + 1                                        AS month_key,
    f.pu_location_key, f.vendor_key, f.rate_code_key, f.payment_type_key, f.passenger_key, f.distance_band_key,
    COUNT_BIG(*)                                                                AS trips,                 -- K01
    SUM(CASE WHEN f.total_amount IS NOT NULL THEN 1 ELSE 0 END)                 AS revenue_trips,         -- n(F)
    SUM(f.total_amount)                                                         AS revenue,               -- K07
    SUM(CASE WHEN f.is_passenger_recorded = 1 THEN CAST(f.passenger_count AS INT) END) AS passenger_sum, -- K02
    SUM(CAST(f.is_passenger_recorded AS INT))                                   AS passenger_recorded_trips, -- K13 của K02
    SUM(CASE WHEN f.passenger_count IS NULL THEN 1 ELSE 0 END)                  AS passenger_missing_trips,  -- K03
    SUM(CASE WHEN f.is_k09_eligible = 1 THEN f.trip_distance END)              AS k09_distance_sum,
    SUM(CAST(f.is_k09_eligible AS INT))                                         AS k09_count,
    SUM(CASE WHEN f.is_k10_eligible = 1 THEN CAST(f.trip_duration_sec AS BIGINT) END) AS k10_duration_sum,
    SUM(CAST(f.is_k10_eligible AS INT))                                         AS k10_count,
    SUM(CASE WHEN f.is_k11_eligible = 1 THEN f.trip_speed_mph END)             AS k11_speed_sum,
    SUM(CAST(f.is_k11_eligible AS INT))                                         AS k11_count,
    SUM(CASE WHEN f.is_k12_eligible = 1 THEN f.fare_amount END)                AS k12_fare_sum,
    SUM(CASE WHEN f.is_k12_eligible = 1 THEN f.tip_amount END)                 AS k12_tip_sum,
    SUM(CAST(f.is_k12_eligible AS INT))                                         AS k12_count,
    -- K15: tổng và số chuyến có ghi nhận của từng thành phần tiền trên F; K16: chênh lệch đối soát
    SUM(CASE WHEN f.total_amount IS NOT NULL THEN f.fare_amount END)            AS fare_amount,
    SUM(CASE WHEN f.total_amount IS NOT NULL THEN f.extra END)                  AS extra,
    SUM(CASE WHEN f.total_amount IS NOT NULL THEN f.mta_tax END)                AS mta_tax,
    SUM(CASE WHEN f.total_amount IS NOT NULL THEN f.tip_amount END)             AS tip_amount,
    SUM(CASE WHEN f.total_amount IS NOT NULL THEN f.tolls_amount END)           AS tolls_amount,
    SUM(CASE WHEN f.total_amount IS NOT NULL THEN f.improvement_surcharge END)  AS improvement_surcharge,
    SUM(CASE WHEN f.total_amount IS NOT NULL THEN f.congestion_surcharge END)   AS congestion_surcharge,
    SUM(CASE WHEN f.total_amount IS NOT NULL THEN f.airport_fee END)            AS airport_fee,
    SUM(CASE WHEN f.total_amount IS NOT NULL AND f.fare_amount IS NOT NULL THEN 1 ELSE 0 END)           AS fare_count,
    SUM(CASE WHEN f.total_amount IS NOT NULL AND f.extra IS NOT NULL THEN 1 ELSE 0 END)                 AS extra_count,
    SUM(CASE WHEN f.total_amount IS NOT NULL AND f.mta_tax IS NOT NULL THEN 1 ELSE 0 END)               AS mta_tax_count,
    SUM(CASE WHEN f.total_amount IS NOT NULL AND f.tip_amount IS NOT NULL THEN 1 ELSE 0 END)            AS tip_count,
    SUM(CASE WHEN f.total_amount IS NOT NULL AND f.tolls_amount IS NOT NULL THEN 1 ELSE 0 END)          AS tolls_count,
    SUM(CASE WHEN f.total_amount IS NOT NULL AND f.improvement_surcharge IS NOT NULL THEN 1 ELSE 0 END) AS improvement_count,
    SUM(CASE WHEN f.total_amount IS NOT NULL AND f.congestion_surcharge IS NOT NULL THEN 1 ELSE 0 END)  AS congestion_count,
    SUM(CASE WHEN f.total_amount IS NOT NULL AND f.airport_fee IS NOT NULL THEN 1 ELSE 0 END)           AS airport_count,
    SUM(f.amount_gap)                                                           AS amount_gap
FROM dbo.FACT_TRIP f
JOIN bi.dim_month m ON m.month_key = (f.pickup_date_key / 100) * 100 + 1
WHERE f.is_pickup_in_scope = 1
GROUP BY (f.pickup_date_key / 100) * 100 + 1, f.pu_location_key, f.vendor_key, f.rate_code_key, f.payment_type_key,
         f.passenger_key, f.distance_band_key;
GO

-- Tuyến đón -> trả theo tháng đón (B07, K14)
CREATE OR ALTER VIEW bi.fact_route_month AS
SELECT (f.pickup_date_key / 100) * 100 + 1 AS month_key, f.pu_location_key, f.do_location_key,
       COUNT_BIG(*) AS trips, SUM(f.total_amount) AS revenue
FROM dbo.FACT_TRIP f
JOIN bi.dim_month m ON m.month_key = (f.pickup_date_key / 100) * 100 + 1
WHERE f.is_pickup_in_scope = 1
GROUP BY (f.pickup_date_key / 100) * 100 + 1, f.pu_location_key, f.do_location_key;
GO

SELECT N'Đã tạo schema bi' AS ket_qua, (SELECT COUNT(*) FROM bi.dim_month) AS so_thang_da_nap;
