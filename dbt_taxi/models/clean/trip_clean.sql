{#
  DF03 – bước 2 của data firewall: các dòng được nạp, đã tính sẵn khóa, độ đo và cờ (báo cáo GĐ2, mục 3.4.1, Bảng 3.11).
    d = trip_distance (mile), s = thời lượng (giây), v = 3.600 × d / s (mph)
    is_pickup_in_scope    : đón trong 2023–2024 (tập T, K01)
    is_dropoff_in_scope   : trả hợp lệ trong 2023–2024 (K06)
    is_passenger_recorded : T, passenger_count có giá trị, không âm (K02)
    is_k09_eligible       : T, 0 < d <= 100                          (R09)
    is_k10_eligible       : T, 0 < s <= 86.400                       (R08)
    is_k11_eligible       : T, d > 0, 0 < s <= 86.400, v <= 100      (R08, R10)
    is_k12_eligible       : T, payment_type = 1, fare > 0, tip >= 0
  Sửa (fix): R04 passenger rỗng -> khóa -1; R05 RatecodeID rỗng -> khóa -1 (ở fact_trip); R06 ngày trả ngoài DIM_DATE -> -1.
#}
{{ config(materialized='table') }}

with v as (
    select * from {{ ref('trip_flagged') }} where reject_rule is null
),
f as (
    select v.*,
           case when in_t = 1 and trip_distance > 0 and trip_distance <= 100 then 1 else 0 end as k09,
           case when in_t = 1 and sec > 0 and sec <= 86400 then 1 else 0 end as k10,
           case when in_t = 1 and trip_distance > 0 and sec > 0 and sec <= 86400
                 and 3600.0 * trip_distance / sec <= 100 then 1 else 0 end as k11,
           case when in_t = 1 and payment_type = 1 and fare_amount > 0 and tip_amount >= 0 then 1 else 0 end as k12
    from v
)
select
    cast(source_file as char(7))                                        as source_file,
    source_row_no,
    tpep_pickup_datetime                                                as pickup_datetime,
    tpep_dropoff_datetime                                               as dropoff_datetime,
    cast(tpep_pickup_datetime as date)                                  as pickup_date,
    cast(tpep_dropoff_datetime as date)                                 as dropoff_date,
    cast({{ date_key('tpep_pickup_datetime') }} as int)                 as pickup_date_key,
    cast({{ date_key('tpep_dropoff_datetime') }} as int)                as dropoff_date_key,
    cast(datepart(hour, tpep_pickup_datetime) as smallint)              as pickup_hour_key,
    cast(datepart(hour, tpep_dropoff_datetime) as smallint)             as dropoff_hour_key,
    VendorID                                                            as vendor_id,
    RatecodeID                                                          as rate_code_id,
    payment_type                                                        as payment_type_id,
    PULocationID                                                        as pu_location_id,
    DOLocationID                                                        as do_location_id,
    cast(case when passenger_count between 0 and 9 then passenger_count else -1 end as smallint) as passenger_key,
    cast(case when trip_distance is null or trip_distance < 0 then 9
              when trip_distance = 0 then 0 when trip_distance < 1 then 1 when trip_distance < 3 then 2
              when trip_distance < 5 then 3 when trip_distance < 10 then 4 else 5 end as smallint) as distance_band_key,
    -- độ đo
    cast(passenger_count as tinyint)                                    as passenger_count,
    cast(trip_distance as decimal(9,2))                                 as trip_distance,
    cast(case when abs(sec) <= 2147483647 then sec end as int)          as trip_duration_sec,
    cast(case when k11 = 1 then round(3600.0 * trip_distance / sec, 2) end as decimal(9,2)) as trip_speed_mph,
    cast(fare_amount as decimal(10,2))                                  as fare_amount,
    cast(extra as decimal(10,2))                                        as extra,
    cast(mta_tax as decimal(10,2))                                      as mta_tax,
    cast(tip_amount as decimal(10,2))                                   as tip_amount,
    cast(tolls_amount as decimal(10,2))                                 as tolls_amount,
    cast(improvement_surcharge as decimal(10,2))                        as improvement_surcharge,
    cast(congestion_surcharge as decimal(10,2))                         as congestion_surcharge,
    cast(airport_fee as decimal(10,2))                                  as airport_fee,
    cast(total_amount as decimal(10,2))                                 as total_amount,
    cast(cast(total_amount as decimal(10,2)) - (
         cast(fare_amount as decimal(10,2)) + cast(extra as decimal(10,2)) + cast(mta_tax as decimal(10,2))
       + cast(tip_amount as decimal(10,2)) + cast(tolls_amount as decimal(10,2))
       + cast(improvement_surcharge as decimal(10,2)) + coalesce(cast(congestion_surcharge as decimal(10,2)), 0)
       + coalesce(cast(airport_fee as decimal(10,2)), 0)) as decimal(10,2)) as amount_gap,      -- K16, R13
    -- cờ phạm vi và điều kiện
    cast(in_t as tinyint)                                               as is_pickup_in_scope,
    cast(in_d as tinyint)                                               as is_dropoff_in_scope,
    cast(case when in_t = 1 and passenger_count >= 0 then 1 else 0 end as tinyint) as is_passenger_recorded,
    cast(k09 as tinyint) as is_k09_eligible,
    cast(k10 as tinyint) as is_k10_eligible,
    cast(k11 as tinyint) as is_k11_eligible,
    cast(k12 as tinyint) as is_k12_eligible,
    -- chỉ dùng để đếm quy tắc
    dup_no, sec, store_and_fwd_flag
from f
