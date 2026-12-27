{#
  DF03 – nhật ký dòng được SỬA từng giá trị (data firewall: fix).
  Chỉ ghi quy tắc ít dòng: R06 (ngày trả ngoài DIM_DATE -> dropoff_date_key = -1).
  Các quy tắc áp dụng cho hàng triệu dòng (R04, R05, R12) chỉ đếm số dòng ở meta.event_log (DQ_FIX).
#}
{{ config(materialized='incremental', incremental_strategy='append', as_columnstore=false) }}

with fixes as (
    select 'R06' as rule_id, source_file, source_row_no, 'dropoff_date_key' as column_name,
           coalesce(convert(nvarchar(19), dropoff_datetime, 120), 'NULL') as old_value, '-1' as new_value
    from {{ ref('trip_clean') }}
    where dropoff_date_key = -1
),
mx as ({{ max_key('log_id') }})

select
    cast(mx.max_key + row_number() over (order by f.rule_id, f.source_row_no) as bigint) as log_id,
    cast({{ var('etl_run_id') }} as int)            as etl_run_id,
    cast(f.rule_id as char(3))                      as rule_id,
    cast(f.source_file as char(7))                  as source_file,
    f.source_row_no,
    cast(f.column_name as nvarchar(100))            as column_name,
    cast(f.old_value as nvarchar(200))              as old_value,
    cast(f.new_value as nvarchar(200))              as new_value,
    cast(sysdatetime() as datetime2(0))             as logged_at
from fixes f cross join mx
