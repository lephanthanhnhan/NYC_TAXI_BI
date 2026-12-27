{#
  Thuộc tính hiện tại của mỗi khu vực – nguồn cho snapshot SCD2 và DIM_LOCATION (báo cáo GĐ2, mục 3.3.2, Bảng 3.5).
  R12: 264 giữ "Unknown", 265 (Borough = "N/A") -> "Outside of NYC"; has_boundary = 0 cho mã không có trong Boundary.
  zone_label: tên trùng (Corona 56/57, Governor's Island 103/104/105) được ghi kèm mã.
#}
{{ config(materialized='table', as_columnstore=false) }}

with z as (
    select LocationID as location_id, ltrim(rtrim(Borough)) as borough_raw, ltrim(rtrim(Zone)) as zone,
           ltrim(rtrim(service_zone)) as service_zone,
           count(*) over (partition by ltrim(rtrim(Zone))) as same_name
    from {{ source('stage', 'stg_zone') }}
),
b as (select distinct LocationID from {{ source('stage', 'stg_zone_boundary') }} where LocationID is not null)

select
    cast(z.location_id as smallint)                                          as location_id,
    cast(z.zone as nvarchar(100))                                            as zone,
    cast(case when z.location_id = 264 then N'Unknown (264)'
              when z.location_id = 265 then N'Outside of NYC (265)'
              when z.same_name > 1 then z.zone + N' (' + cast(z.location_id as nvarchar(5)) + N')'
              else z.zone end as nvarchar(110))                              as zone_label,
    cast(case when z.location_id = 265 and z.borough_raw = 'N/A' then N'Outside of NYC'
              else z.borough_raw end as nvarchar(30))                        as borough,
    cast(z.service_zone as nvarchar(20))                                     as service_zone,
    cast(case when z.borough_raw in ('Manhattan', 'Brooklyn', 'Queens', 'Bronx', 'Staten Island') then N'Năm borough'
              when z.borough_raw = 'EWR' then N'EWR'
              when z.location_id = 265 then N'Ngoài NYC (265)'
              else N'Không xác định (264)' end as nvarchar(30))              as borough_group,
    cast(case when z.borough_raw in ('Manhattan', 'Brooklyn', 'Queens', 'Bronx', 'Staten Island') then 1 else 0 end
         as tinyint)                                                         as is_five_borough,
    cast(case when b.LocationID is not null then 1 else 0 end as tinyint)   as has_boundary,
    cast(case when z.location_id in (1, 132, 138) then 1 else 0 end as tinyint) as is_airport
from z
left join b on b.LocationID = z.location_id
