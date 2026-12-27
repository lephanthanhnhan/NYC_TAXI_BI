"""
BLOCK 1 – EXTRACT: đọc 1 tệp tháng yellow_tripdata_YYYY-MM.parquet (data flow DF01).

Chọn tháng (Bài 4 – incremental extract theo LSET):
  - biến runtime "month" (vd 2023-05) nếu được truyền -> nạp lại đúng tháng đó;
  - nếu không: tháng = LSET của data flow fact_trip (tháng kế tiếp tháng đã nạp vào DDS).

Nguyên tắc Stage: giữ nguyên giá trị nguồn. Chỉ áp dụng R03 (schema drift):
  Airport_fee -> airport_fee; các cột mã về số nguyên. Gắn source_file (tháng của tệp) và
  source_row_no (số thứ tự dòng trong tệp) làm định danh bản ghi nguồn.
"""
from pathlib import Path

import pandas as pd

from mage_taxi.utils.stage_helpers import (FIRST_MONTH, INT_COLUMNS, LAST_MONTH, RAW_DIR, TRIP_COLUMNS,
                                           next_month)

if 'data_loader' not in globals():
    from mage_ai.data_preparation.decorators import data_loader
if 'test' not in globals():
    from mage_ai.data_preparation.decorators import test


@data_loader
def load_data(*args, **kwargs) -> pd.DataFrame:
    month = (kwargs.get('month') or '').strip() or next_month()
    if not (FIRST_MONTH <= month <= LAST_MONTH):
        raise ValueError(f'Tháng {month} ngoài phạm vi {FIRST_MONTH} – {LAST_MONTH} (đã nạp hết 24 tháng?)')
    path = Path(RAW_DIR) / f'yellow_tripdata_{month}.parquet'
    if not path.exists():
        raise FileNotFoundError(f'Không thấy tệp nguồn: {path}')

    df = pd.read_parquet(path)
    renamed = {c: c.lower() for c in df.columns if c.lower() == 'airport_fee' and c != 'airport_fee'}
    df = df.rename(columns=renamed)                                      # R03: Airport_fee -> airport_fee
    missing = [c for c in TRIP_COLUMNS if c not in df.columns]
    if missing:
        raise ValueError(f'Tệp {path.name} thiếu cột: {missing}')
    df = df[TRIP_COLUMNS]
    for c in INT_COLUMNS:                                                # R03: int32 / int64 / double -> số nguyên
        df[c] = pd.to_numeric(df[c], errors='raise').astype('Int64')
    df['store_and_fwd_flag'] = df['store_and_fwd_flag'].astype('string')
    df['source_file'] = month
    df['source_row_no'] = range(1, len(df) + 1)
    print(f'Đọc {len(df):,} dòng × 19 cột từ {path.name}; đổi tên cột: {renamed or "không"}')
    return df


@test
def test_output(output, *args) -> None:
    assert output is not None and len(output) > 0, 'Tệp nguồn rỗng'
    assert output['source_row_no'].is_unique
    assert output['source_file'].nunique() == 1
