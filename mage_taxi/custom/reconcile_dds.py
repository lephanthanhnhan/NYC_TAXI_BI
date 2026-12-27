"""
BLOCK 4 – DF14 reconcile_dds: đối soát DDS (báo cáo GĐ2, Bảng 5.2). Mỗi phép kiểm tra -> 1 sự kiện RECONCILE.

Số mong đợi của từng tệp tháng được tính ĐỘC LẬP bằng DuckDB trên tệp PARQUET gốc
(Giai_doan_2/ket_qua_theo_tep.py -> ket_qua_theo_tep.json), không dựa vào kết quả của SQL Server.
"""
import json
from pathlib import Path

from mage_taxi.utils import etl_metadata as meta
from mage_taxi.utils.stage_helpers import connect

if 'custom' not in globals():
    from mage_ai.data_preparation.decorators import custom
if 'test' not in globals():
    from mage_ai.data_preparation.decorators import test

DF_RECONCILE = 14
TOL = 0.01
EXPECTED = Path('/home/src/Giai_doan_2/ket_qua_theo_tep.json')

BATCH = "FROM dbo.FACT_TRIP WHERE source_file = ?"


def checks(month: str, exp: dict, dq: dict, run_id: int):
    """(tên, SQL giá trị thực, tham số, giá trị mong đợi)"""
    e = exp[month]
    loaded = None  # tính trong reconcile()
    return [
        ('Số dòng Stage = số dòng tệp nguồn', 'SELECT COUNT(*) FROM Taxi_Stage.dbo.stg_trip', (), e['rows_read']),
        ('R01: số dòng bị loại (ngoài phạm vi)',
         'SELECT COUNT(*) FROM Taxi_Stage.dbo.stg_reject WHERE etl_run_id = ?', (run_id,), e['r01']),
        ('Số dòng FACT_TRIP của tệp', f'SELECT COUNT(*) {BATCH}', (month,), e['fact_rows']),
        ('K01 của tệp (is_pickup_in_scope = 1)', f'SELECT SUM(CAST(is_pickup_in_scope AS INT)) {BATCH}', (month,), e['k01']),
        ('K06 của tệp (is_dropoff_in_scope = 1)', f'SELECT SUM(CAST(is_dropoff_in_scope AS INT)) {BATCH}', (month,), e['k06']),
        ('K07 của tệp (tổng total_amount, vai trò đón)',
         f'SELECT SUM(CASE WHEN is_pickup_in_scope = 1 THEN total_amount END) {BATCH}', (month,), e['k07']),
        ('Tổng amount_gap của tệp (K16)', f'SELECT SUM(amount_gap) {BATCH}', (month,), e['amount_gap_sum']),
        ('K03 của tệp (thiếu số khách)',
         f'SELECT SUM(CASE WHEN is_pickup_in_scope = 1 AND passenger_count IS NULL THEN 1 ELSE 0 END) {BATCH}', (month,), e['k03']),
        ('K13 của K09', f'SELECT SUM(CAST(is_k09_eligible AS INT)) {BATCH}', (month,), e['k13_k09']),
        ('K13 của K10', f'SELECT SUM(CAST(is_k10_eligible AS INT)) {BATCH}', (month,), e['k13_k10']),
        ('K13 của K11', f'SELECT SUM(CAST(is_k11_eligible AS INT)) {BATCH}', (month,), e['k13_k11']),
        ('K13 của K12', f'SELECT SUM(CAST(is_k12_eligible AS INT)) {BATCH}', (month,), e['k13_k12']),
        ('R02: bản ghi trùng được giữ lại', None, (), e['r02'], dq.get('R02')),
        ('R04: passenger_key = −1', f'SELECT SUM(CASE WHEN passenger_key = -1 THEN 1 ELSE 0 END) {BATCH}', (month,), e['r04']),
        ('R05: rate_code_key = −1', f'SELECT SUM(CASE WHEN rate_code_key = -1 THEN 1 ELSE 0 END) {BATCH}', (month,), e['r05']),
        ('R06: dropoff_date_key = −1', f'SELECT SUM(CASE WHEN dropoff_date_key = -1 THEN 1 ELSE 0 END) {BATCH}', (month,), e['r06']),
        ('Khóa −1 ngoài các trường hợp R04, R05, R06',
         f"""SELECT COUNT(*) {BATCH} AND -1 IN (pickup_date_key, pickup_hour_key, dropoff_hour_key, pu_location_key,
             do_location_key, vendor_key, payment_type_key, distance_band_key)""", (month,), 0),
        ('Tích lũy: số dòng FACT_TRIP = tổng mong đợi của các tệp đã nạp', 'SELECT COUNT_BIG(*) FROM dbo.FACT_TRIP', (),
         'LOADED'),
        ('Tích lũy: SUM(pickup_count) FACT_ZONE_HOURLY = K01 FACT_TRIP',
         'SELECT SUM(CAST(pickup_count AS BIGINT)) FROM dbo.FACT_ZONE_HOURLY', (),
         'SELECT SUM(CAST(is_pickup_in_scope AS BIGINT)) FROM dbo.FACT_TRIP'),
        ('Tích lũy: SUM(dropoff_count) FACT_ZONE_HOURLY = K06 FACT_TRIP',
         'SELECT SUM(CAST(dropoff_count AS BIGINT)) FROM dbo.FACT_ZONE_HOURLY', (),
         'SELECT SUM(CAST(is_dropoff_in_scope AS BIGINT)) FROM dbo.FACT_TRIP'),
        ('DIM_DATE đủ 733 ngày', 'SELECT COUNT(*) FROM dbo.DIM_DATE WHERE date_key > 0', (), 733),
        ('DIM_LOCATION: 265 khu vực hiện hành', 'SELECT COUNT(*) FROM dbo.DIM_LOCATION WHERE location_id > 0 AND is_current = 1',
         (), 265),
    ]


@custom
def reconcile(ctx: dict, *args, **kwargs) -> dict:
    run_id, month = ctx['run_id'], ctx['month']
    try:
        meta.flow_start(run_id, DF_RECONCILE, ctx['cet'])
        exp = json.loads(EXPECTED.read_text(encoding='utf-8'))['theo_tep']
        passed, failed = 0, []
        with connect('SQL_DB_DDS') as conn:
            cur = conn.cursor()
            files = [r[0].strip() for r in cur.execute('SELECT DISTINCT source_file FROM dbo.FACT_TRIP').fetchall()]
            loaded_expected = sum(exp[f]['fact_rows'] for f in files)
            items = checks(month, exp, ctx.get('dq', {}), run_id)
            for item in items:
                name, sql_actual, params, expected = item[:4]
                actual = item[4] if sql_actual is None else cur.execute(sql_actual, *params).fetchone()[0]
                if expected == 'LOADED':
                    expected = loaded_expected
                elif isinstance(expected, str):
                    expected = cur.execute(expected).fetchone()[0]
                ok = actual is not None and abs(float(actual) - float(expected)) <= TOL
                meta.log_event(run_id, meta.RECONCILE, meta.SUCCESS if ok else meta.FAILED, data_flow_id=DF_RECONCILE,
                               message=f'{name}: mong đợi {expected}, thực tế {actual} – {"khớp" if ok else "LỆCH"}')
                print(f'  {"✅" if ok else "❌"} {name}: mong đợi {expected}, thực tế {actual}')
                passed += ok
                if not ok:
                    failed.append(name)

        meta.flow_end(run_id, DF_RECONCILE, not failed, rows=len(items),
                      message=f'{passed}/{len(items)} kiểm tra khớp' + (f'; lệch: {failed}' if failed else ''))
        if failed:
            raise RuntimeError(f'Đối soát lệch: {failed}')
        return {**ctx, 'reconcile_passed': passed, 'reconcile_total': len(items), 'files_loaded': len(files)}

    except Exception as e:
        meta.fail_run(run_id, e)
        raise


@test
def test_output(output, *args) -> None:
    assert output['reconcile_passed'] == output['reconcile_total']
