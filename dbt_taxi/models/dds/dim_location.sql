{#
  DF06 – DIM_LOCATION (báo cáo GĐ2, mục 3.3.2, Bảng 3.5, 4.5).
  - borough, service_zone: SCD2 (từ snapshot) -> mỗi lần đổi là một phiên bản (location_key mới).
  - zone, zone_label, borough_group, has_boundary, is_airport: SCD1 -> ghi đè trên mọi phiên bản.
  - Phiên bản đầu tiên có hiệu lực từ 1900-01-01 để chuyến quá khứ tra được khóa.
  MERGE theo (location_id, effective_date): không xóa dòng nên khóa ngoại từ bảng Fact luôn hợp lệ.
#}
{{ config(materialized='incremental', alias='DIM_LOCATION', incremental_strategy='merge',
          unique_key=['location_id', 'effective_date']) }}

with snap as (
    select location_id, borough, service_zone, dbt_valid_from, dbt_valid_to,
           row_number() over (partition by location_id order by dbt_valid_from) as version_no
    from {{ ref('snap_location') }}
),
cur as (select * from {{ ref('location_current') }}),
src as (
    select
        cast(s.location_id as smallint)                                                         as location_id,
        cast(case when s.version_no = 1 then '1900-01-01' else cast(s.dbt_valid_from as date) end as date) as effective_date,
        cast(coalesce(cast(s.dbt_valid_to as date), '9999-12-31') as date)                     as expiry_date,
        cast(case when s.dbt_valid_to is null then 1 else 0 end as tinyint)                    as is_current,
        c.zone, c.zone_label, s.borough, s.service_zone, c.borough_group, c.is_five_borough, c.has_boundary, c.is_airport
    from snap s
    join cur c on c.location_id = s.location_id
    union all
    select cast(-1 as smallint), cast('1900-01-01' as date), cast('9999-12-31' as date), cast(1 as tinyint),
           N'Unknown', N'Unknown', N'Unknown', N'Unknown', N'Không xác định', cast(0 as tinyint), cast(0 as tinyint),
           cast(0 as tinyint)
),
e  as ({{ existing_rows('location_key', ['location_id', 'effective_date']) }}),
mx as ({{ max_key('location_key') }})

select
    cast({{ surrogate_key('location_key', 'src.location_id = -1', 'src.location_id, src.effective_date') }} as int) as location_key,
    src.location_id, src.zone, src.zone_label, src.borough, src.service_zone, src.borough_group,
    src.is_five_borough, src.has_boundary, src.is_airport, src.effective_date, src.expiry_date, src.is_current,
    {{ dim_audit_columns() }}
from src
cross join mx
{{ join_existing(['location_id', 'effective_date']) }}
