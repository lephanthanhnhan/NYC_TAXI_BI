/* =====================================================================
   01 – BẢNG VÙNG STAGE (Taxi_Stage)
   Nguyên tắc (Bài 4 – Loading the stage): lấy dữ liệu ra nhanh, giữ nguyên giá trị nguồn.
   Stage chỉ làm đúng 1 việc biến đổi: thống nhất tên và kiểu cột giữa 24 tệp (R03 – schema drift).

   stg_trip          : 1 tệp tháng của Yellow Taxi Trip Records (19 cột nguồn + 4 cột kiểm toán).
                       Nạp theo từng tháng: mỗi lần chạy TRUNCATE rồi nạp tệp tháng kế tiếp.
   stg_zone          : Taxi Zone Lookup (265 dòng), nạp lại toàn bộ mỗi lần.
   stg_zone_boundary : thuộc tính của Taxi Zone Boundary (bảng DBF trong taxi_zones.zip, 263 dòng).
   ===================================================================== */
USE Taxi_Stage;
GO

IF OBJECT_ID('dbo.stg_trip', 'U') IS NULL
CREATE TABLE dbo.stg_trip (
    -- 19 thuộc tính nguồn (tên thống nhất, airport_fee viết thường)
    VendorID               INT           NULL,
    tpep_pickup_datetime   DATETIME2(0)  NULL,
    tpep_dropoff_datetime  DATETIME2(0)  NULL,
    passenger_count        INT           NULL,
    trip_distance          FLOAT         NULL,
    RatecodeID             INT           NULL,
    store_and_fwd_flag     NVARCHAR(5)   NULL,
    PULocationID           INT           NULL,
    DOLocationID           INT           NULL,
    payment_type           INT           NULL,
    fare_amount            FLOAT         NULL,
    extra                  FLOAT         NULL,
    mta_tax                FLOAT         NULL,
    tip_amount             FLOAT         NULL,
    tolls_amount           FLOAT         NULL,
    improvement_surcharge  FLOAT         NULL,
    total_amount           FLOAT         NULL,
    congestion_surcharge   FLOAT         NULL,
    airport_fee            FLOAT         NULL,
    -- cột kiểm toán
    source_file            CHAR(7)       NOT NULL,   -- tháng của tệp, vd 2023-01
    source_row_no          INT           NOT NULL,   -- số thứ tự dòng trong tệp (1, 2, ...): định danh chuyến từ nguồn
    etl_run_id             INT           NOT NULL,
    load_timestamp         DATETIME2(0)  NOT NULL
);
GO

IF OBJECT_ID('dbo.stg_zone', 'U') IS NULL
CREATE TABLE dbo.stg_zone (
    LocationID     INT            NOT NULL,
    Borough        NVARCHAR(50)   NULL,
    Zone           NVARCHAR(100)  NULL,
    service_zone   NVARCHAR(50)   NULL,
    source_file    NVARCHAR(100)  NOT NULL,
    etl_run_id     INT            NOT NULL,
    load_timestamp DATETIME2(0)   NOT NULL
);
GO

IF OBJECT_ID('dbo.stg_zone_boundary', 'U') IS NULL
CREATE TABLE dbo.stg_zone_boundary (
    OBJECTID       INT            NOT NULL,
    Shape_Leng     FLOAT          NULL,
    Shape_Area     FLOAT          NULL,
    zone           NVARCHAR(100)  NULL,
    LocationID     INT            NULL,
    borough        NVARCHAR(50)   NULL,
    source_file    NVARCHAR(100)  NOT NULL,
    etl_run_id     INT            NOT NULL,
    load_timestamp DATETIME2(0)   NOT NULL
);
GO

SELECT name FROM sys.tables ORDER BY name;
