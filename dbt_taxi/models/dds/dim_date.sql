{#
  DF04 – DIM_DATE (báo cáo GĐ2, mục 3.3.1, Bảng 3.4, 4.5). Sinh đủ 733 ngày 31/12/2022 – 01/01/2025.
  - date_key = yyyymmdd (ngoại lệ có chủ ý); thành viên Unknown = -1.
  - day_of_week: 1 = thứ Hai ... 7 = Chủ nhật (1900-01-01 là thứ Hai, không phụ thuộc cài đặt ngôn ngữ).
  - is_in_scope = 1 cho 731 ngày 2023–2024 (mẫu số K22).
#}
{{ config(materialized='incremental', alias='DIM_DATE', incremental_strategy='merge', unique_key='date_key') }}

with digits as (
    select n from (values (0),(1),(2),(3),(4),(5),(6),(7),(8),(9)) as t(n)
),
days as (
    select dateadd(day, a.n + 10 * b.n + 100 * c.n, cast('2022-12-31' as date)) as d
    from digits a cross join digits b cross join digits c
    where a.n + 10 * b.n + 100 * c.n <= datediff(day, '2022-12-31', '2025-01-01')
),
base as (select d, datediff(day, '19000101', d) % 7 as dow0 from days)

select
    cast(year(d) * 10000 + month(d) * 100 + day(d) as int)                  as date_key,
    d                                                                         as full_date,
    cast(day(d) as tinyint)                                                   as day_of_month,
    cast(dow0 + 1 as tinyint)                                                 as day_of_week,
    cast(case dow0 when 0 then 'Monday' when 1 then 'Tuesday' when 2 then 'Wednesday' when 3 then 'Thursday'
                   when 4 then 'Friday' when 5 then 'Saturday' else 'Sunday' end as nvarchar(10)) as day_name,
    cast(case when dow0 >= 5 then 1 else 0 end as tinyint)                   as is_weekend,
    cast(datepart(iso_week, d) as tinyint)                                    as iso_week,
    cast(year(dateadd(day, 3 - dow0, d)) as smallint)                         as iso_year,
    cast(month(d) as tinyint)                                                 as [month],
    cast(datename(month, d) as nvarchar(10))                                  as month_name,
    cast(convert(char(7), d, 126) as char(7))                                 as year_month,
    cast(datepart(quarter, d) as tinyint)                                     as [quarter],
    cast(year(d) as smallint)                                                 as [year],
    cast(case when h.holiday_name is not null then 1 else 0 end as tinyint)  as is_holiday,
    cast(coalesce(h.holiday_name, 'None') as nvarchar(40))                    as holiday_name,
    cast(case when year(d) in (2023, 2024) then 1 else 0 end as tinyint)     as is_in_scope,
    cast(case when dateadd(year, -1, d) >= '2022-12-31'
              then year(dateadd(year, -1, d)) * 10000 + month(dateadd(year, -1, d)) * 100 + day(dateadd(year, -1, d))
         end as int)                                                          as prev_year_date_key,
    cast({{ var('etl_run_id') }} as int)                                      as etl_run_id,
    cast(sysdatetime() as datetime2(0))                                       as load_date
from base
left join {{ ref('us_holidays') }} h on cast(h.holiday_date as date) = base.d

union all   -- thành viên Unknown
select -1, null, null, null, 'Unknown', null, null, null, null, 'Unknown', 'Unknown', null, null, null, 'Unknown', 0, null,
       cast({{ var('etl_run_id') }} as int), cast(sysdatetime() as datetime2(0))
