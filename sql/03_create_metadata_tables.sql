/* =====================================================================
   03 – METADATA CHO QUY TRÌNH ETL VÀ KIỂM TOÁN (Taxi_DDS, schema meta)
   Chạy lại được nhiều lần: bảng chỉ tạo khi chưa có, dữ liệu danh mục được MERGE.

   ETL process metadata : meta.package, meta.data_flow, meta.status
   Data quality metadata: meta.dq_rule
   Audit metadata       : meta.etl_run_log, meta.event_type, meta.event_log

   Nạp gia tăng theo tháng (Bài 4 – Incremental extract với LSET / CET):
     data flow fact_trip (DF12) lưu LSET = ngày đầu của tháng KẾ TIẾP tháng đã nạp thành công vào DDS.
     Ví dụ đã nạp xong tệp 2023-01 -> LSET = 2023-02-01 -> source_to_stage lần sau tự lấy tệp 2023-02.
   ===================================================================== */
USE Taxi_DDS;
GO
IF SCHEMA_ID('meta') IS NULL EXEC('CREATE SCHEMA meta');
GO

/* ---------- meta.status ---------------------------------------------- */
IF OBJECT_ID('meta.status', 'U') IS NULL
CREATE TABLE meta.status (
    status_id   TINYINT       NOT NULL PRIMARY KEY,
    status_name NVARCHAR(20)  NOT NULL,
    description NVARCHAR(200) NULL
);
GO
MERGE meta.status AS t
USING (VALUES
    (0, N'Not run', N'Data flow chưa chạy lần nào'),
    (1, N'Success', N'Chạy thành công'),
    (2, N'Failed',  N'Lỗi, dừng pipeline; LSET không đổi'),
    (3, N'Running', N'Đang chạy'),
    (4, N'Warning', N'Thành công nhưng có quy tắc loại W bị vi phạm')
) AS s (status_id, status_name, description) ON t.status_id = s.status_id
WHEN MATCHED THEN UPDATE SET status_name = s.status_name, description = s.description
WHEN NOT MATCHED THEN INSERT VALUES (s.status_id, s.status_name, s.description);
GO

/* ---------- meta.package --------------------------------------------- */
IF OBJECT_ID('meta.package', 'U') IS NULL
CREATE TABLE meta.package (
    package_id   INT           NOT NULL PRIMARY KEY,
    package_name NVARCHAR(100) NOT NULL UNIQUE,
    description  NVARCHAR(500) NULL,
    tool         NVARCHAR(50)  NULL,
    schedule     NVARCHAR(100) NULL,
    is_active    BIT           NOT NULL DEFAULT 1
);
GO
MERGE meta.package AS t
USING (VALUES
    (1, N'source_to_stage', N'Nạp 1 tệp tháng yellow_tripdata (19 cột) vào Taxi_Stage.dbo.stg_trip; nạp lại Taxi Zone Lookup và Boundary',
        N'Mage.ai', N'Theo tháng (TLC công bố tệp mới mỗi tháng), chạy thủ công', 1),
    (2, N'stage_to_dds', N'Làm sạch Stage (R01 – R14) và nạp lược đồ chòm sao (FACT_TRIP, FACT_ZONE_HOURLY) vào Taxi_DDS',
        N'Mage.ai + dbt', N'Theo tháng, chạy sau source_to_stage', 1)
) AS s (package_id, package_name, description, tool, schedule, is_active) ON t.package_id = s.package_id
WHEN MATCHED THEN UPDATE SET package_name = s.package_name, description = s.description,
                             tool = s.tool, schedule = s.schedule, is_active = s.is_active
WHEN NOT MATCHED THEN INSERT VALUES (s.package_id, s.package_name, s.description, s.tool, s.schedule, s.is_active);
GO

/* ---------- meta.etl_run_log ----------------------------------------- */
IF OBJECT_ID('meta.etl_run_log', 'U') IS NULL
CREATE TABLE meta.etl_run_log (
    run_id        INT IDENTITY(1,1) PRIMARY KEY,
    package_id    INT            NOT NULL REFERENCES meta.package (package_id),
    start_time    DATETIME2(0)   NOT NULL,
    end_time      DATETIME2(0)   NULL,
    source_file   NVARCHAR(260)  NULL,           -- tháng của tệp được nạp, vd 2023-01
    rows_read     INT            NULL,
    rows_loaded   INT            NULL,
    rows_rejected INT            NULL,
    rows_fixed    INT            NULL,
    status_id     TINYINT        NOT NULL REFERENCES meta.status (status_id),
    triggered_by  NVARCHAR(100)  NULL DEFAULT SUSER_SNAME(),
    message       NVARCHAR(4000) NULL
);
GO

/* ---------- meta.data_flow ------------------------------------------- */
IF OBJECT_ID('meta.data_flow', 'U') IS NULL
CREATE TABLE meta.data_flow (
    data_flow_id   INT            NOT NULL PRIMARY KEY,
    data_flow_name NVARCHAR(100)  NOT NULL UNIQUE,     -- = tên block Mage.ai hoặc model dbt
    package_id     INT            NOT NULL REFERENCES meta.package (package_id),
    step_order     TINYINT        NOT NULL,
    source_object  NVARCHAR(200)  NULL,
    target_object  NVARCHAR(200)  NULL,
    load_type      NVARCHAR(30)   NULL,                -- Incremental / Full / Upsert / SCD2 / Insert-only / Snapshot / Check
    transformation NVARCHAR(500)  NULL,
    LSET           DATETIME2(0)   NULL,                -- Last Successful Extraction Time
    CET            DATETIME2(0)   NULL,                -- Current Extraction Time
    status_id      TINYINT        NOT NULL DEFAULT 0 REFERENCES meta.status (status_id),
    last_run_id    INT            NULL REFERENCES meta.etl_run_log (run_id)
);
GO
MERGE meta.data_flow AS t
USING (VALUES
 ( 1, N'load_stg_trip',      1,  1, N'yellow_tripdata_YYYY-MM.parquet', N'Taxi_Stage.dbo.stg_trip',
      N'Incremental', N'Mỗi lần 1 tệp tháng (tháng = LSET của fact_trip); R03 thống nhất tên, kiểu cột; gắn source_row_no'),
 ( 2, N'load_stg_zone',      1,  2, N'taxi_zone_lookup.csv, taxi_zones.zip (DBF)',
      N'Taxi_Stage.dbo.stg_zone, stg_zone_boundary', N'Full', N'Giữ nguyên chuỗi "N/A"'),
 ( 3, N'clean_trip',         2,  1, N'Taxi_Stage.dbo.stg_trip',
      N'Taxi_Stage.dbo.trip_flagged, trip_clean, stg_reject, stg_fix_log', N'Full', N'Data firewall R01 – R14; tính khóa, cờ, s, v, amount_gap'),
 ( 4, N'dim_date',           2,  2, N'Script lịch 31/12/2022 – 01/01/2025 + seed us_holidays', N'Taxi_DDS.dbo.DIM_DATE',
      N'Upsert', N'733 ngày; ngày lễ liên bang Mỹ; is_in_scope; prev_year_date_key'),
 ( 5, N'dim_hour',           2,  3, N'Script 24 giờ', N'Taxi_DDS.dbo.DIM_HOUR', N'Upsert', N'Giờ → buổi, giờ cao điểm'),
 ( 6, N'dim_location',       2,  4, N'stg_zone, stg_zone_boundary', N'Taxi_DDS.dbo.DIM_LOCATION', N'SCD2',
      N'R12; SCD2 borough, service_zone; SCD1 tên khu vực'),
 ( 7, N'dim_vendor',         2,  5, N'seed vendor + trip_clean', N'Taxi_DDS.dbo.DIM_VENDOR', N'Upsert', N'SCD1'),
 ( 8, N'dim_rate_code',      2,  6, N'seed rate_code + trip_clean', N'Taxi_DDS.dbo.DIM_RATE_CODE', N'Upsert', N'SCD1; R05'),
 ( 9, N'dim_payment_type',   2,  7, N'seed payment_type + trip_clean', N'Taxi_DDS.dbo.DIM_PAYMENT_TYPE', N'Upsert', N'SCD1'),
 (10, N'dim_passenger',      2,  8, N'Script 0 – 9 khách', N'Taxi_DDS.dbo.DIM_PASSENGER', N'Upsert', N'Nhóm khách; R04'),
 (11, N'dim_distance_band',  2,  9, N'Script nhóm quãng đường', N'Taxi_DDS.dbo.DIM_DISTANCE_BAND', N'Upsert', N'7 nhóm (mục 2.2)'),
 (12, N'fact_trip',          2, 10, N'trip_clean, DIM_*', N'Taxi_DDS.dbo.FACT_TRIP', N'Insert-only',
      N'Tra khóa chiều (−1 khi hụt); chỉ thêm tệp tháng chưa có; LSET = đầu tháng kế tiếp tháng đã nạp'),
 (13, N'fact_zone_hourly',   2, 11, N'FACT_TRIP', N'Taxi_DDS.dbo.FACT_ZONE_HOURLY', N'Snapshot',
      N'Periodic snapshot khu vực × ngày × giờ; tính lại các ngày có trong lô'),
 (14, N'reconcile_dds',      2, 12, N'FACT_TRIP, trip_clean, kết quả DuckDB theo tệp', N'meta.event_log', N'Check', N'Đối soát (báo cáo GĐ2, Bảng 5.2)')
) AS s (data_flow_id, data_flow_name, package_id, step_order, source_object, target_object, load_type, transformation)
ON t.data_flow_id = s.data_flow_id
WHEN MATCHED THEN UPDATE SET data_flow_name = s.data_flow_name, package_id = s.package_id, step_order = s.step_order,
     source_object = s.source_object, target_object = s.target_object, load_type = s.load_type,
     transformation = s.transformation
WHEN NOT MATCHED THEN INSERT (data_flow_id, data_flow_name, package_id, step_order, source_object, target_object,
                              load_type, transformation)
     VALUES (s.data_flow_id, s.data_flow_name, s.package_id, s.step_order, s.source_object, s.target_object,
             s.load_type, s.transformation);
GO

/* ---------- meta.dq_rule ---------------------------------------------
   rule_type    : E = Error, W = Warning
   rule_category: I = Incoming (kiểm tra từng dòng), C = Cross-check (đối chiếu nhiều cột / nguồn)
   risk_level   : 1 (thấp) – 5 (cao)
   action       : R = Reject (loại), A = Allow (cho qua, gắn cờ), F = Fix (sửa trước khi nạp)
   --------------------------------------------------------------------- */
IF OBJECT_ID('meta.dq_rule', 'U') IS NULL
CREATE TABLE meta.dq_rule (
    rule_id       CHAR(3)        NOT NULL PRIMARY KEY,
    rule_name     NVARCHAR(200)  NOT NULL,
    rule_type     CHAR(1)        NOT NULL CHECK (rule_type IN ('E', 'W')),
    rule_category CHAR(1)        NOT NULL CHECK (rule_category IN ('I', 'C')),
    risk_level    TINYINT        NOT NULL CHECK (risk_level BETWEEN 1 AND 5),
    action        CHAR(1)        NOT NULL CHECK (action IN ('R', 'A', 'F')),
    rule_status   CHAR(1)        NOT NULL DEFAULT 'A' CHECK (rule_status IN ('A', 'D')),
    target_column NVARCHAR(200)  NULL,
    description   NVARCHAR(1000) NULL
);
GO
MERGE meta.dq_rule AS t
USING (VALUES
 ('R01', N'Ngoài phạm vi: thời điểm đón ngoài 2023–2024 và không có lượt trả hợp lệ trong 2023–2024', 'E','I',4,'R',
         N'tpep_pickup_datetime, tpep_dropoff_datetime', N'Không đóng góp vào K01 lẫn K06 (báo cáo GĐ2, mục 3.2)'),
 ('R02', N'Bản ghi trùng toàn bộ 19 thuộc tính: giữ lại',                     'W','I',2,'A', N'19 thuộc tính',
         N'Nguồn không có mã chuyến, K01 tính từng bản ghi (mục 2.2); chỉ đếm số bản sao'),
 ('R03', N'Thống nhất tên và kiểu dữ liệu giữa các tệp (schema drift)',     'W','I',1,'F', N'Airport_fee, VendorID, passenger_count, …',
         N'Áp dụng ở bước Source -> Staging'),
 ('R04', N'passenger_count thiếu -> passenger_key = −1 (Thiếu)',              'W','C',2,'F', N'passenger_count',
         N'Trùng khớp payment_type = 0 (Flex Fare). Chỉ đếm số dòng'),
 ('R05', N'RatecodeID thiếu -> rate_code_key = −1 (Thiếu mã), khác mã 99',   'W','C',2,'F', N'RatecodeID', N'Chỉ đếm số dòng'),
 ('R06', N'Ngày trả ngoài phạm vi DIM_DATE -> dropoff_date_key = −1',        'W','I',2,'F', N'tpep_dropoff_datetime',
         N'Ghi từng dòng vào stg_fix_log'),
 ('R07', N'Phụ phí thiếu (congestion_surcharge, airport_fee) giữ NULL',      'W','I',1,'A', N'congestion_surcharge, airport_fee', NULL),
 ('R08', N'Thời lượng <= 0 hoặc > 24 giờ: không tính K10, K11',              'W','C',3,'A', N'tpep_pickup_datetime, tpep_dropoff_datetime', NULL),
 ('R09', N'Quãng đường <= 0 hoặc > 100 mile: không tính K09',                'W','C',3,'A', N'trip_distance', NULL),
 ('R10', N'Tốc độ > 100 mph: không tính K11',                                'W','C',2,'A', N'trip_distance, thời lượng', NULL),
 ('R11', N'total_amount < 0: giữ nguyên trong K07',                          'W','C',3,'A', N'total_amount', N'Giữ dấu theo nguồn (mục 2.2, K07)'),
 ('R12', N'Mã khu vực 264, 265: gán nhãn, has_boundary = 0',                 'W','I',1,'F', N'PULocationID, DOLocationID',
         N'Đếm số chuyến có ít nhất một đầu là 264 hoặc 265'),
 ('R13', N'total_amount khác tổng các khoản thành phần: lưu amount_gap',     'W','C',2,'A', N'total_amount', N'K16'),
 ('R14', N'Thời điểm trả sớm hơn thời điểm đón: không tính lượt trả (K06)',  'W','C',2,'A', N'tpep_dropoff_datetime', NULL)
) AS s (rule_id, rule_name, rule_type, rule_category, risk_level, action, target_column, description)
ON t.rule_id = s.rule_id
WHEN MATCHED THEN UPDATE SET rule_name = s.rule_name, rule_type = s.rule_type, rule_category = s.rule_category,
     risk_level = s.risk_level, action = s.action, target_column = s.target_column, description = s.description
WHEN NOT MATCHED THEN INSERT (rule_id, rule_name, rule_type, rule_category, risk_level, action, target_column, description)
     VALUES (s.rule_id, s.rule_name, s.rule_type, s.rule_category, s.risk_level, s.action, s.target_column, s.description);
GO

/* ---------- meta.event_type ------------------------------------------ */
IF OBJECT_ID('meta.event_type', 'U') IS NULL
CREATE TABLE meta.event_type (
    event_type_id   TINYINT       NOT NULL PRIMARY KEY,
    event_type_name NVARCHAR(30)  NOT NULL UNIQUE,
    description     NVARCHAR(200) NULL
);
GO
MERGE meta.event_type AS t
USING (VALUES
    ( 1, N'RUN_START',     N'Bắt đầu một lần chạy package'),
    ( 2, N'RUN_END',       N'Kết thúc lần chạy'),
    ( 3, N'FLOW_START',    N'Bắt đầu một data flow'),
    ( 4, N'FLOW_END',      N'Kết thúc data flow, kèm số dòng'),
    ( 5, N'DQ_REJECT',     N'Dòng bị loại theo một quy tắc'),
    ( 6, N'DQ_FIX',        N'Dòng được sửa / gắn cờ theo một quy tắc'),
    ( 7, N'DQ_TEST',       N'Kết quả một dbt test (đạt / không đạt)'),
    ( 8, N'RECONCILE',     N'Kết quả một phép đối soát'),
    ( 9, N'ERROR',         N'Lỗi làm dừng data flow'),
    (10, N'MANUAL_CHANGE', N'Sửa dữ liệu hoặc metadata thủ công')
) AS s (event_type_id, event_type_name, description) ON t.event_type_id = s.event_type_id
WHEN MATCHED THEN UPDATE SET event_type_name = s.event_type_name, description = s.description
WHEN NOT MATCHED THEN INSERT VALUES (s.event_type_id, s.event_type_name, s.description);
GO

/* ---------- meta.event_log ------------------------------------------- */
IF OBJECT_ID('meta.event_log', 'U') IS NULL
CREATE TABLE meta.event_log (
    event_id      BIGINT IDENTITY(1,1) PRIMARY KEY,
    run_id        INT            NOT NULL REFERENCES meta.etl_run_log (run_id),
    event_type_id TINYINT        NOT NULL REFERENCES meta.event_type (event_type_id),
    data_flow_id  INT            NULL REFERENCES meta.data_flow (data_flow_id),
    rule_id       CHAR(3)        NULL REFERENCES meta.dq_rule (rule_id),
    event_time    DATETIME2(0)   NOT NULL DEFAULT SYSDATETIME(),
    rows_affected INT            NULL,
    status_id     TINYINT        NOT NULL REFERENCES meta.status (status_id),
    message       NVARCHAR(4000) NULL,
    executed_by   NVARCHAR(100)  NULL DEFAULT SUSER_SNAME()
);
GO

/* ---------- Kiểm tra ---------------------------------------------------- */
SELECT 'package' AS bang, COUNT(*) AS so_dong FROM meta.package
UNION ALL SELECT 'data_flow',   COUNT(*) FROM meta.data_flow
UNION ALL SELECT 'status',      COUNT(*) FROM meta.status
UNION ALL SELECT 'dq_rule',     COUNT(*) FROM meta.dq_rule
UNION ALL SELECT 'event_type',  COUNT(*) FROM meta.event_type
UNION ALL SELECT 'etl_run_log', COUNT(*) FROM meta.etl_run_log
UNION ALL SELECT 'event_log',   COUNT(*) FROM meta.event_log;
