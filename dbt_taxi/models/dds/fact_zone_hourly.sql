{#
  DF13 – FACT_ZONE_HOURLY (báo cáo GĐ2, mục 3.4.2, Bảng 3.13, 4.8) – Periodic Snapshot.
  Grain: 1 dòng = 1 khu vực × 1 ngày × 1 giờ, gộp hai vai trò:
    lượt đón tính vào khu vực / ngày / giờ đón (is_pickup_in_scope = 1),
    lượt trả tính vào khu vực / ngày / giờ trả (is_dropoff_in_scope = 1).
  Mỗi lần nạp: tính lại TOÀN BỘ các ngày có trong lô từ FACT_TRIP (delete+insert theo date_key), vì một ngày có thể
  có chuyến nằm ở tệp tháng khác (chuyến qua nửa đêm cuối tháng, bản ghi khác tháng của tệp).
#}
{{ config(materialized='incremental', alias='FACT_ZONE_HOURLY', incremental_strategy='delete+insert',
          unique_key='date_key') }}

with d as (
    select pickup_date_key as dk from {{ ref('trip_clean') }} where is_pickup_in_scope = 1
    union
    select dropoff_date_key from {{ ref('trip_clean') }} where is_dropoff_in_scope = 1
),
pk as (
    select f.pickup_date_key as date_key, f.pickup_hour_key as hour_key, f.pu_location_key as location_key,
           count(*) as pickup_count, 0 as dropoff_count,
           sum(f.total_amount) as total_amount_sum,
           sum(case when f.is_passenger_recorded = 1 then cast(f.passenger_count as int) end) as passenger_sum,
           sum(case when f.passenger_count is null then 1 else 0 end) as passenger_missing_count,
           sum(case when f.is_k09_eligible = 1 then f.trip_distance end) as k09_distance_sum,
           sum(cast(f.is_k09_eligible as int)) as k09_count,
           sum(case when f.is_k10_eligible = 1 then cast(f.trip_duration_sec as bigint) end) as k10_duration_sum,
           sum(cast(f.is_k10_eligible as int)) as k10_count,
           sum(case when f.is_k11_eligible = 1 then f.trip_speed_mph end) as k11_speed_sum,
           sum(cast(f.is_k11_eligible as int)) as k11_count,
           sum(case when f.is_k12_eligible = 1 then f.fare_amount end) as k12_fare_sum,
           sum(case when f.is_k12_eligible = 1 then f.tip_amount end) as k12_tip_sum,
           sum(cast(f.is_k12_eligible as int)) as k12_count
    from {{ ref('fact_trip') }} f
    where f.is_pickup_in_scope = 1 and f.pickup_date_key in (select dk from d)
    group by f.pickup_date_key, f.pickup_hour_key, f.pu_location_key
),
dr (date_key, hour_key, location_key, pickup_count, dropoff_count, total_amount_sum, passenger_sum,
    passenger_missing_count, k09_distance_sum, k09_count, k10_duration_sum, k10_count, k11_speed_sum, k11_count,
    k12_fare_sum, k12_tip_sum, k12_count) as (
    select f.dropoff_date_key, f.dropoff_hour_key, f.do_location_key, 0, count(*),
           null, null, 0, null, 0, null, 0, null, 0, null, null, 0
    from {{ ref('fact_trip') }} f
    where f.is_dropoff_in_scope = 1 and f.dropoff_date_key in (select dk from d)
    group by f.dropoff_date_key, f.dropoff_hour_key, f.do_location_key
),
u as (select * from pk union all select * from dr)

select
    cast(date_key as int) as date_key, cast(hour_key as smallint) as hour_key, cast(location_key as int) as location_key,
    cast(sum(pickup_count) as int)              as pickup_count,
    cast(sum(dropoff_count) as int)             as dropoff_count,
    cast(sum(total_amount_sum) as decimal(14,2)) as total_amount_sum,
    cast(sum(passenger_sum) as int)             as passenger_sum,
    cast(sum(passenger_missing_count) as int)   as passenger_missing_count,
    cast(sum(k09_distance_sum) as decimal(14,2)) as k09_distance_sum,
    cast(sum(k09_count) as int)                 as k09_count,
    cast(sum(k10_duration_sum) as bigint)       as k10_duration_sum,
    cast(sum(k10_count) as int)                 as k10_count,
    cast(sum(k11_speed_sum) as decimal(14,2))   as k11_speed_sum,
    cast(sum(k11_count) as int)                 as k11_count,
    cast(sum(k12_fare_sum) as decimal(14,2))    as k12_fare_sum,
    cast(sum(k12_tip_sum) as decimal(14,2))     as k12_tip_sum,
    cast(sum(k12_count) as int)                 as k12_count,
    cast({{ var('etl_run_id') }} as int)        as etl_run_id,
    cast(sysdatetime() as datetime2(0))         as load_date
from u
group by date_key, hour_key, location_key
