{#
  DF05 – DIM_HOUR (báo cáo GĐ2, mục 3.3.1, Bảng 3.4). hour_key = giờ 0 – 23; Unknown = -1.
  Buổi: Khuya 00–05, Sáng 06–09, Ban ngày 10–15, Chiều cao điểm 16–19, Tối 20–23; is_peak_hour = 1 cho 16:00–19:59.
#}
{{ config(materialized='incremental', alias='DIM_HOUR', incremental_strategy='merge', unique_key='hour_key') }}

with h as (
    select top (24) cast(row_number() over (order by (select null)) - 1 as smallint) as hr
    from sys.all_objects
)
select
    hr                                                                                    as hour_key,
    cast(right('0' + cast(hr as varchar(2)), 2) + ':00–' + right('0' + cast(hr as varchar(2)), 2) + ':59'
         as nvarchar(11))                                                                 as hour_label,
    cast(case when hr <= 5 then N'Khuya' when hr <= 9 then N'Sáng' when hr <= 15 then N'Ban ngày'
              when hr <= 19 then N'Chiều cao điểm' else N'Tối' end as nvarchar(20))       as day_period,
    cast(case when hr between 16 and 19 then 1 else 0 end as tinyint)                    as is_peak_hour,
    cast({{ var('etl_run_id') }} as int)                                                  as etl_run_id,
    cast(sysdatetime() as datetime2(0))                                                   as load_date
from h
union all
select cast(-1 as smallint), N'Unknown', N'Unknown', cast(0 as tinyint),
       cast({{ var('etl_run_id') }} as int), cast(sysdatetime() as datetime2(0))
