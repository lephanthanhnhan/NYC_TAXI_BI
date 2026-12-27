"""
BLOCK 1 – mở lần chạy package stage_to_dds (package 2): meta.etl_run_log (Running) + RUN_START.
Lô = tệp tháng đang nằm trong Taxi_Stage.dbo.stg_trip (nạp bởi source_to_stage).
"""
from mage_taxi.utils import etl_metadata as meta

if 'custom' not in globals():
    from mage_ai.data_preparation.decorators import custom
if 'test' not in globals():
    from mage_ai.data_preparation.decorators import test

PACKAGE_ID = 2


@custom
def start(*args, **kwargs) -> dict:
    rows_read, n_files, month = meta.query(
        'SELECT COUNT(*), COUNT(DISTINCT source_file), MAX(source_file) FROM dbo.stg_trip', database='SQL_DB_STAGE')
    if rows_read == 0:
        raise ValueError('stg_trip đang rỗng: chạy pipeline source_to_stage trước.')
    if n_files != 1:
        raise ValueError(f'stg_trip phải chứa đúng 1 tệp tháng, hiện có {n_files}.')
    month = month.strip()
    run_id, cet = meta.start_run(PACKAGE_ID, source_file=month, rows_read=rows_read)
    print(f'etl_run_id = {run_id}, CET = {cet}, lô {month}: {rows_read:,} dòng')
    return {'run_id': run_id, 'cet': cet.strftime('%Y-%m-%d %H:%M:%S'), 'rows_read': rows_read, 'month': month}


@test
def test_output(output, *args) -> None:
    assert output['run_id'] > 0
