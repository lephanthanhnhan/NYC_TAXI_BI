{#
  DF10 – DIM_PASSENGER (báo cáo GĐ2, mục 3.3.3, Bảng 3.6). passenger_key = số khách 0 – 9; -1 = Thiếu (NULL, R04).
  Nhóm theo B05: 1; 2–4; ≥5; 0 khách (bất thường); Thiếu.
#}
{{ config(materialized='incremental', alias='DIM_PASSENGER', incremental_strategy='merge', unique_key='passenger_key') }}

with p as (
    select top (10) cast(row_number() over (order by (select null)) - 1 as smallint) as n from sys.all_objects
),
src as (
    select n as passenger_key, cast(n as tinyint) as passenger_count,
           case when n = 0 then N'0 khách' when n = 1 then N'1 khách' when n <= 4 then N'2–4 khách'
                else N'≥5 khách' end as passenger_group,
           cast(1 as tinyint) as is_recorded
    from p
    union all
    select cast(-1 as smallint), null, N'Thiếu (NULL)', cast(0 as tinyint)
)
select passenger_key, passenger_count, cast(passenger_group as nvarchar(20)) as passenger_group, is_recorded,
       cast({{ var('etl_run_id') }} as int) as etl_run_id, cast(sysdatetime() as datetime2(0)) as load_date
from src
