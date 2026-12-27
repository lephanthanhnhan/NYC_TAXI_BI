{#
  DF03 – nhật ký dòng bị LOẠI (data firewall: reject). Incremental: mỗi lần chạy ghi nối thêm, giữ lịch sử.
#}
{{ config(materialized='incremental', incremental_strategy='append', as_columnstore=false) }}

with r as (
    select reject_rule as rule_id, source_file, source_row_no,
           'tpep_pickup_datetime, tpep_dropoff_datetime' as column_name,
           convert(nvarchar(19), tpep_pickup_datetime, 120) + ' -> ' + coalesce(convert(nvarchar(19), tpep_dropoff_datetime, 120), 'NULL') as old_value
    from {{ ref('trip_flagged') }}
    where reject_rule is not null
),
mx as ({{ max_key('log_id') }})

select
    cast(mx.max_key + row_number() over (order by r.source_row_no) as bigint) as log_id,
    cast({{ var('etl_run_id') }} as int)            as etl_run_id,
    cast(r.rule_id as char(3))                      as rule_id,
    cast(r.source_file as char(7))                  as source_file,
    r.source_row_no,
    cast(r.column_name as nvarchar(100))            as column_name,
    cast(r.old_value as nvarchar(200))              as old_value,
    cast(sysdatetime() as datetime2(0))             as logged_at
from r cross join mx
