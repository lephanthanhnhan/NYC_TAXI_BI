/* =====================================================================
   09 – XÓA KHO VÀ METADATA ĐỂ NẠP LẠI TỪ ĐẦU  (CẨN THẬN: không hoàn tác được)
   Dùng khi muốn chạy lại toàn bộ từ tháng 2023-01. Danh mục metadata (package, data_flow, dq_rule, ...)
   được giữ nguyên; chỉ xóa dữ liệu kho, nhật ký chạy và đặt lại LSET / CET.
   ===================================================================== */
USE Taxi_DDS;
GO
-- 1. Bảng Fact, bảng chiều, snapshot SCD2, seed
DECLARE @sql NVARCHAR(MAX) = N'';
SELECT @sql += N'ALTER TABLE ' + QUOTENAME(SCHEMA_NAME(t.schema_id)) + N'.' + QUOTENAME(t.name)
             + N' DROP CONSTRAINT ' + QUOTENAME(fk.name) + N'; '
FROM sys.foreign_keys fk JOIN sys.tables t ON t.object_id = fk.parent_object_id
WHERE t.name IN ('FACT_TRIP', 'FACT_ZONE_HOURLY');
EXEC (@sql);
GO
DROP TABLE IF EXISTS dbo.FACT_ZONE_HOURLY, dbo.FACT_TRIP,
    dbo.DIM_DATE, dbo.DIM_HOUR, dbo.DIM_LOCATION, dbo.DIM_VENDOR, dbo.DIM_RATE_CODE, dbo.DIM_PAYMENT_TYPE,
    dbo.DIM_PASSENGER, dbo.DIM_DISTANCE_BAND,
    snap.snap_location, seed.us_holidays, seed.vendor, seed.rate_code, seed.payment_type;
GO
-- 2. Nhật ký chạy và trạng thái data flow
DELETE FROM meta.event_log;
UPDATE meta.data_flow SET LSET = NULL, CET = NULL, status_id = 0, last_run_id = NULL;
DELETE FROM meta.etl_run_log;
DBCC CHECKIDENT ('meta.event_log', RESEED, 0);
DBCC CHECKIDENT ('meta.etl_run_log', RESEED, 0);
GO
-- 3. Vùng Stage
USE Taxi_Stage;
GO
DROP TABLE IF EXISTS dbo.trip_flagged, dbo.trip_clean, dbo.stg_reject, dbo.stg_fix_log, dbo.location_current;
TRUNCATE TABLE dbo.stg_trip;
TRUNCATE TABLE dbo.stg_zone;
TRUNCATE TABLE dbo.stg_zone_boundary;
GO
SELECT N'Đã xóa kho; chạy source_to_stage rồi stage_to_dds để nạp lại từ tháng 2023-01' AS ket_qua;
