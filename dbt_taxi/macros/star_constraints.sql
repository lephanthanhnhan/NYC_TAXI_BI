{#
  Khóa chính, ràng buộc duy nhất và khóa ngoại của lược đồ DDS (báo cáo GĐ2, mục 4.3, Bảng 4.3 – 4.4).
  Chạy ở on-run-end của mỗi lần dbt build; chỉ tạo khi chưa có. Bảng chiều được nạp bằng MERGE (không xóa dòng)
  nên các khóa ngoại tồn tại liên tục và CSDL tự chặn khóa ngoại mồ côi ngay khi INSERT vào bảng Fact.
#}
{% macro add_star_constraints() %}
USE [{{ target.database }}];
{%- set dims = [
    ('DIM_DATE', 'date_key', 'int'), ('DIM_HOUR', 'hour_key', 'smallint'),
    ('DIM_LOCATION', 'location_key', 'int'), ('DIM_VENDOR', 'vendor_key', 'smallint'),
    ('DIM_RATE_CODE', 'rate_code_key', 'smallint'), ('DIM_PAYMENT_TYPE', 'payment_type_key', 'smallint'),
    ('DIM_PASSENGER', 'passenger_key', 'smallint'), ('DIM_DISTANCE_BAND', 'distance_band_key', 'smallint'),
] -%}
{#- 1. Khóa chính bảng chiều (bảng lưu theo hàng -> PRIMARY KEY CLUSTERED) #}
{%- for t, k, ty in dims %}
IF OBJECT_ID('dbo.{{ t }}') IS NOT NULL AND OBJECT_ID('dbo.PK_{{ t }}') IS NULL
BEGIN
    EXEC ('ALTER TABLE dbo.{{ t }} ALTER COLUMN {{ k }} {{ ty }} NOT NULL');
    EXEC ('ALTER TABLE dbo.{{ t }} ADD CONSTRAINT PK_{{ t }} PRIMARY KEY CLUSTERED ({{ k }})');
END;
{%- endfor %}

{#- 2. FACT_TRIP: columnstore + khóa chính NONCLUSTERED trip_key + UNIQUE (source_file, source_row_no) #}
IF OBJECT_ID('dbo.FACT_TRIP') IS NOT NULL AND OBJECT_ID('dbo.PK_FACT_TRIP') IS NULL
BEGIN
    EXEC ('ALTER TABLE dbo.FACT_TRIP ALTER COLUMN trip_key bigint NOT NULL');
    EXEC ('ALTER TABLE dbo.FACT_TRIP ADD CONSTRAINT PK_FACT_TRIP PRIMARY KEY NONCLUSTERED (trip_key)');
END;
IF OBJECT_ID('dbo.FACT_TRIP') IS NOT NULL AND OBJECT_ID('dbo.UQ_FACT_TRIP_source') IS NULL
BEGIN
    EXEC ('ALTER TABLE dbo.FACT_TRIP ALTER COLUMN source_file char(7) NOT NULL');
    EXEC ('ALTER TABLE dbo.FACT_TRIP ALTER COLUMN source_row_no int NOT NULL');
    EXEC ('ALTER TABLE dbo.FACT_TRIP ADD CONSTRAINT UQ_FACT_TRIP_source UNIQUE NONCLUSTERED (source_file, source_row_no)');
END;

{#- 3. FACT_ZONE_HOURLY: khóa chính là tổ hợp ba khóa ngoại #}
IF OBJECT_ID('dbo.FACT_ZONE_HOURLY') IS NOT NULL AND OBJECT_ID('dbo.PK_FACT_ZONE_HOURLY') IS NULL
BEGIN
    EXEC ('ALTER TABLE dbo.FACT_ZONE_HOURLY ALTER COLUMN date_key int NOT NULL');
    EXEC ('ALTER TABLE dbo.FACT_ZONE_HOURLY ALTER COLUMN hour_key smallint NOT NULL');
    EXEC ('ALTER TABLE dbo.FACT_ZONE_HOURLY ALTER COLUMN location_key int NOT NULL');
    EXEC ('ALTER TABLE dbo.FACT_ZONE_HOURLY ADD CONSTRAINT PK_FACT_ZONE_HOURLY PRIMARY KEY CLUSTERED (date_key, hour_key, location_key)');
END;

{#- 4. Khóa ngoại (Bảng 4.4) #}
{%- set fks = [
    ('FACT_TRIP', 'pickup_date_key', 'DIM_DATE', 'date_key'), ('FACT_TRIP', 'dropoff_date_key', 'DIM_DATE', 'date_key'),
    ('FACT_TRIP', 'pickup_hour_key', 'DIM_HOUR', 'hour_key'), ('FACT_TRIP', 'dropoff_hour_key', 'DIM_HOUR', 'hour_key'),
    ('FACT_TRIP', 'pu_location_key', 'DIM_LOCATION', 'location_key'), ('FACT_TRIP', 'do_location_key', 'DIM_LOCATION', 'location_key'),
    ('FACT_TRIP', 'vendor_key', 'DIM_VENDOR', 'vendor_key'), ('FACT_TRIP', 'rate_code_key', 'DIM_RATE_CODE', 'rate_code_key'),
    ('FACT_TRIP', 'payment_type_key', 'DIM_PAYMENT_TYPE', 'payment_type_key'),
    ('FACT_TRIP', 'passenger_key', 'DIM_PASSENGER', 'passenger_key'),
    ('FACT_TRIP', 'distance_band_key', 'DIM_DISTANCE_BAND', 'distance_band_key'),
    ('FACT_ZONE_HOURLY', 'date_key', 'DIM_DATE', 'date_key'), ('FACT_ZONE_HOURLY', 'hour_key', 'DIM_HOUR', 'hour_key'),
    ('FACT_ZONE_HOURLY', 'location_key', 'DIM_LOCATION', 'location_key'),
] -%}
{%- for f, c, d, k in fks %}
IF OBJECT_ID('dbo.{{ f }}') IS NOT NULL AND OBJECT_ID('dbo.{{ d }}') IS NOT NULL
   AND OBJECT_ID('dbo.FK_{{ f }}_{{ c }}') IS NULL
    EXEC ('ALTER TABLE dbo.{{ f }} WITH CHECK ADD CONSTRAINT FK_{{ f }}_{{ c }} FOREIGN KEY ({{ c }}) REFERENCES dbo.{{ d }} ({{ k }})');
{%- endfor %}
{% endmacro %}
