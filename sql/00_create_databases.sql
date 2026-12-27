/* =====================================================================
   00 – TẠO CSDL VÀ TÀI KHOẢN ETL (NYC Yellow Taxi 2023–2024)
   Chạy 1 lần trong SSMS bằng tài khoản Windows (quyền sysadmin).

   - Kiến trúc Single DDS (Bài 2): Taxi_Stage (vùng Stage) và Taxi_DDS (kho dữ liệu chiều).
   - Recovery model SIMPLE: mỗi lần nạp ghi vài triệu dòng; FULL làm file log phình rất nhanh.
   - Tài khoản etl_user: dùng lại login của mini project nếu đã có; nếu chưa có thì tạo mới
     (đổi mật khẩu, rồi ghi cùng mật khẩu đó vào file .env: SQL_PASSWORD).
   ===================================================================== */

IF DB_ID('Taxi_Stage') IS NULL CREATE DATABASE Taxi_Stage;
IF DB_ID('Taxi_DDS')   IS NULL CREATE DATABASE Taxi_DDS;
GO
ALTER DATABASE Taxi_Stage SET RECOVERY SIMPLE;
ALTER DATABASE Taxi_DDS   SET RECOVERY SIMPLE;
GO

IF SUSER_ID('etl_user') IS NULL
    CREATE LOGIN etl_user WITH PASSWORD = 'DoiMatKhauO_Day#2026', CHECK_POLICY = ON;
GO

USE Taxi_Stage;
IF USER_ID('etl_user') IS NULL CREATE USER etl_user FOR LOGIN etl_user;
ALTER ROLE db_owner ADD MEMBER etl_user;
GO

USE Taxi_DDS;
IF USER_ID('etl_user') IS NULL CREATE USER etl_user FOR LOGIN etl_user;
ALTER ROLE db_owner ADD MEMBER etl_user;
GO

SELECT name, recovery_model_desc FROM sys.databases WHERE name LIKE 'Taxi%';
