{#
  DF11 – DIM_DISTANCE_BAND (báo cáo GĐ2, mục 2.2 và Bảng 3.6, 3.7): 0 mile; (0, 1); [1, 3); [3, 5); [5, 10); ≥ 10;
  thiếu hoặc không hợp lệ (khóa 9); Unknown (-1). Khóa tính sẵn ở trip_clean.distance_band_key.
#}
{{ config(materialized='incremental', alias='DIM_DISTANCE_BAND', incremental_strategy='merge',
          unique_key='distance_band_key') }}

with src as (
    select * from (values
        (0,  N'0 mile',                    0.00,  0.00, 1),
        (1,  N'(0, 1)',                    0.00,  1.00, 2),
        (2,  N'[1, 3)',                    1.00,  3.00, 3),
        (3,  N'[3, 5)',                    3.00,  5.00, 4),
        (4,  N'[5, 10)',                   5.00, 10.00, 5),
        (5,  N'≥ 10',                     10.00,  null, 6),
        (9,  N'Thiếu hoặc không hợp lệ',    null,  null, 7),
        (-1, N'Unknown',                    null,  null, 8)
    ) as t (distance_band_key, band_label, lower_mile, upper_mile, sort_order)
)
select cast(distance_band_key as smallint) as distance_band_key, cast(band_label as nvarchar(30)) as band_label,
       cast(lower_mile as decimal(9,2)) as lower_mile, cast(upper_mile as decimal(9,2)) as upper_mile,
       cast(sort_order as tinyint) as sort_order,
       cast({{ var('etl_run_id') }} as int) as etl_run_id, cast(sysdatetime() as datetime2(0)) as load_date
from src
