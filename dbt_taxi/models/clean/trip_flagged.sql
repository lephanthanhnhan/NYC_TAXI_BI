{#
  DF03 – bước 1 của data firewall (Bài 4: reject / allow / fix).
  - R01 (reject): thời điểm đón ngoài 2023–2024 VÀ không có lượt trả hợp lệ trong 2023–2024
                  -> không đóng góp vào K01 lẫn K06 (báo cáo GĐ2, mục 3.2).
  - R02 (allow) : bản ghi trùng toàn bộ 19 thuộc tính vẫn được giữ (K01 tính từng bản ghi); dup_no > 1 chỉ để đếm.
  Lưu thành TABLE: các model sau đọc lại nhiều lần, tránh tính lại hàm cửa sổ trên ~3 triệu dòng.
#}
{{ config(materialized='table') }}

with s as (
    select t.*,
           datediff_big(second, tpep_pickup_datetime, tpep_dropoff_datetime) as sec,
           case when tpep_pickup_datetime >= '2023-01-01' and tpep_pickup_datetime < '2025-01-01'
                then 1 else 0 end as in_t,
           case when tpep_dropoff_datetime >= tpep_pickup_datetime
                 and tpep_dropoff_datetime >= '2023-01-01' and tpep_dropoff_datetime < '2025-01-01'
                then 1 else 0 end as in_d,
           row_number() over (
               partition by VendorID, tpep_pickup_datetime, tpep_dropoff_datetime, passenger_count, trip_distance,
                            RatecodeID, store_and_fwd_flag, PULocationID, DOLocationID, payment_type, fare_amount,
                            extra, mta_tax, tip_amount, tolls_amount, improvement_surcharge, total_amount,
                            congestion_surcharge, airport_fee
               order by source_row_no) as dup_no
    from {{ source('stage', 'stg_trip') }} t
)
select s.*,
       case when in_t = 0 and in_d = 0 then 'R01' end as reject_rule
from s
