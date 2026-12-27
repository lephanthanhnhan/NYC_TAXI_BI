"""
BLOCK 3 – ghi metadata chất lượng dữ liệu của lần chạy (meta.event_log: DQ_REJECT / DQ_FIX).

Mỗi quy tắc đang dùng (rule_status = 'A') đều có 1 sự kiện, kể cả khi 0 dòng, để chứng minh đã kiểm tra.
  R01 (reject)  : đếm trong stg_reject của lần chạy.
  R06 (fix)     : đếm trong stg_fix_log của lần chạy.
  R03           : áp dụng ở source_to_stage cho mọi dòng của tệp -> số dòng Stage.
  Các quy tắc còn lại: đếm trực tiếp trên trip_clean theo đúng điều kiện ở meta.dq_rule.
rows_fixed của lần chạy = số dòng chịu ít nhất một quy tắc sửa dữ liệu (R04, R05, R06, R12).
"""
from mage_taxi.utils import etl_metadata as meta
from mage_taxi.utils.stage_helpers import connect

if 'custom' not in globals():
    from mage_ai.data_preparation.decorators import custom
if 'test' not in globals():
    from mage_ai.data_preparation.decorators import test

DF_CLEAN = 3
COUNT_SQL = """
SELECT
  SUM(CASE WHEN dup_no > 1 THEN 1 ELSE 0 END)                                           AS R02,
  SUM(CASE WHEN passenger_count IS NULL THEN 1 ELSE 0 END)                              AS R04,
  SUM(CASE WHEN rate_code_id IS NULL THEN 1 ELSE 0 END)                                 AS R05,
  SUM(CASE WHEN congestion_surcharge IS NULL OR airport_fee IS NULL THEN 1 ELSE 0 END)  AS R07,
  SUM(CASE WHEN is_pickup_in_scope = 1 AND is_k10_eligible = 0 THEN 1 ELSE 0 END)       AS R08,
  SUM(CASE WHEN is_pickup_in_scope = 1 AND is_k09_eligible = 0 THEN 1 ELSE 0 END)       AS R09,
  SUM(CASE WHEN is_pickup_in_scope = 1 AND trip_distance > 0 AND sec > 0 AND sec <= 86400
            AND is_k11_eligible = 0 THEN 1 ELSE 0 END)                                  AS R10,
  SUM(CASE WHEN total_amount < 0 THEN 1 ELSE 0 END)                                     AS R11,
  SUM(CASE WHEN pu_location_id IN (264, 265) OR do_location_id IN (264, 265) THEN 1 ELSE 0 END) AS R12,
  SUM(CASE WHEN amount_gap <> 0 THEN 1 ELSE 0 END)                                      AS R13,
  SUM(CASE WHEN dropoff_datetime < pickup_datetime THEN 1 ELSE 0 END)                   AS R14,
  SUM(CASE WHEN passenger_count IS NULL OR rate_code_id IS NULL OR dropoff_date_key = -1
             OR pu_location_id IN (264, 265) OR do_location_id IN (264, 265) THEN 1 ELSE 0 END) AS fixed_rows
FROM dbo.trip_clean
"""


@custom
def log_dq(ctx: dict, *args, **kwargs) -> dict:
    run_id = ctx['run_id']
    try:
        with connect('SQL_DB_STAGE') as conn:
            cur = conn.cursor()
            cur.execute(COUNT_SQL)
            counts = dict(zip([c[0] for c in cur.description], cur.fetchone()))
            counts['R01'] = cur.execute('SELECT COUNT(*) FROM dbo.stg_reject WHERE etl_run_id = ?', run_id).fetchone()[0]
            counts['R06'] = cur.execute('SELECT COUNT(*) FROM dbo.stg_fix_log WHERE etl_run_id = ? AND rule_id = ?',
                                        run_id, 'R06').fetchone()[0]
            counts['R03'] = cur.execute('SELECT COUNT(*) FROM dbo.stg_trip').fetchone()[0]

        with connect('SQL_DB_DDS') as conn:
            rules = conn.cursor().execute("""SELECT rule_id, rule_name, rule_type, action FROM meta.dq_rule
                                             WHERE rule_status = 'A' ORDER BY rule_id""").fetchall()

        for rule_id, rule_name, rule_type, action in rules:
            n = int(counts.get(rule_id) or 0)
            if action == 'R':
                status = meta.SUCCESS if n == 0 else (meta.FAILED if rule_type == 'E' else meta.WARNING)
                meta.log_event(run_id, meta.DQ_REJECT, status, data_flow_id=DF_CLEAN, rule_id=rule_id, rows=n,
                               message=f'{rule_name}: loại {n:,} dòng')
            else:
                meta.log_event(run_id, meta.DQ_FIX, meta.SUCCESS, data_flow_id=DF_CLEAN, rule_id=rule_id, rows=n,
                               message=f'{rule_name}: {n:,} dòng ({"sửa" if action == "F" else "cho qua, gắn cờ"})')
            print(f'  {rule_id} [{action}] {rule_name}: {n:,}')

        n_reject, n_fixed = int(counts['R01']), int(counts['fixed_rows'] or 0)
        print(f'Tổng: loại {n_reject:,} dòng, sửa {n_fixed:,} dòng')
        return {**ctx, 'rows_rejected': n_reject, 'rows_fixed': n_fixed, 'dq': {k: int(v or 0) for k, v in counts.items()}}

    except Exception as e:
        meta.fail_run(run_id, e)
        raise


@test
def test_output(output, *args) -> None:
    assert output['rows_rejected'] >= 0 and output['rows_fixed'] >= 0
