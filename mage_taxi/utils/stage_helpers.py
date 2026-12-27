"""
Tiện ích dùng chung cho các pipeline của đồ án NYC Yellow Taxi.

- TRIP_COLUMNS: 19 thuộc tính nguồn của Yellow Taxi Trip Records (tên đã thống nhất, R03).
- connect(): mở kết nối SQL Server bằng thông tin trong file .env (container chạy với --env-file .env).
- next_month(): tháng cần nạp tiếp theo, lấy từ LSET của data flow fact_trip (Bài 4 – incremental extract).
"""
import os
from datetime import date

import pyodbc

RAW_DIR = '/home/src/data/raw'

# 19 thuộc tính nguồn, đúng thứ tự cột trong Taxi_Stage.dbo.stg_trip
TRIP_COLUMNS = [
    'VendorID', 'tpep_pickup_datetime', 'tpep_dropoff_datetime', 'passenger_count', 'trip_distance',
    'RatecodeID', 'store_and_fwd_flag', 'PULocationID', 'DOLocationID', 'payment_type', 'fare_amount',
    'extra', 'mta_tax', 'tip_amount', 'tolls_amount', 'improvement_surcharge', 'total_amount',
    'congestion_surcharge', 'airport_fee',
]
INT_COLUMNS = ['VendorID', 'passenger_count', 'RatecodeID', 'PULocationID', 'DOLocationID', 'payment_type']
AUDIT_COLUMNS = ['source_file', 'source_row_no', 'etl_run_id', 'load_timestamp']

FIRST_MONTH = '2023-01'
LAST_MONTH = '2024-12'
DF_FACT_TRIP = 12          # meta.data_flow: fact_trip – LSET = đầu tháng kế tiếp tháng đã nạp vào DDS


def _env(name, default=None):
    """Đọc biến môi trường; bỏ dấu nháy nếu .env có ghi "..." (docker --env-file giữ nguyên nháy)."""
    value = os.getenv(name, default)
    if value is None:
        raise RuntimeError(f'Thiếu biến môi trường {name} (kiểm tra file .env)')
    return value.strip().strip('"').strip("'")


def connect(database_env: str) -> pyodbc.Connection:
    """database_env: 'SQL_DB_STAGE' hoặc 'SQL_DB_DDS'."""
    password = _env('SQL_PASSWORD').replace('}', '}}')   # escape cho chuỗi kết nối ODBC
    conn_str = (
        f"DRIVER={{{_env('SQL_DRIVER_DOCKER', 'ODBC Driver 18 for SQL Server')}}};"
        f"SERVER={_env('SQL_HOST_DOCKER', 'host.docker.internal')},{_env('SQL_PORT', '1433')};"
        f"DATABASE={_env(database_env)};"
        f"UID={_env('SQL_USER')};PWD={{{password}}};"
        'Encrypt=yes;TrustServerCertificate=yes;'
    )
    return pyodbc.connect(conn_str, timeout=15)


def month_start(ym: str) -> date:
    return date(int(ym[:4]), int(ym[5:7]), 1)


def month_after(ym: str) -> date:
    y, m = int(ym[:4]), int(ym[5:7])
    return date(y + (m == 12), m % 12 + 1, 1)


def next_month() -> str:
    """LSET của fact_trip = ngày đầu tháng kế tiếp tháng đã nạp. Chưa nạp lần nào -> tháng đầu tiên."""
    with connect('SQL_DB_DDS') as conn:
        lset = conn.cursor().execute('SELECT LSET FROM meta.data_flow WHERE data_flow_id = ?', DF_FACT_TRIP).fetchone()[0]
    return FIRST_MONTH if lset is None else lset.strftime('%Y-%m')
