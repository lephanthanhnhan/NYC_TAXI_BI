{#
  DF12 – FACT_TRIP (báo cáo GĐ2, mục 3.4.1, Bảng 3.10, 4.7). Grain: 1 dòng = 1 bản ghi chuyến đi nguồn.
  - Insert-only theo tệp tháng: tệp đã có trong bảng -> thêm 0 dòng (chạy lại không nhân đôi).
  - Tra khóa chiều; DIM_LOCATION lấy phiên bản còn hiệu lực tại ngày đón (khu vực đón) / ngày trả (khu vực trả);
    tra hụt -> -1 (thành viên Unknown).
  - trip_key: khóa đại diện = khóa lớn nhất hiện có + ROW_NUMBER; (source_file, source_row_no) là chiều thoái hóa, UNIQUE.
  - Lưu dạng clustered columnstore (khoảng 80 triệu dòng, truy vấn tổng hợp).
#}
{{ config(materialized='incremental', alias='FACT_TRIP', incremental_strategy='append', as_columnstore=true) }}

with c as (
    select * from {{ ref('trip_clean') }} t
    {% if is_incremental() %}
    where not exists (select 1 from {{ this }} f where f.source_file = t.source_file)
    {% endif %}
),
mx as ({{ max_key('trip_key') }})

select
    cast(mx.max_key + row_number() over (order by c.source_row_no) as bigint) as trip_key,
    c.pickup_date_key,
    c.dropoff_date_key,
    c.pickup_hour_key,
    c.dropoff_hour_key,
    coalesce(pu.location_key, -1)                                    as pu_location_key,
    coalesce(dl.location_key, -1)                                    as do_location_key,
    cast(coalesce(v.vendor_key, -1) as smallint)                     as vendor_key,
    cast(coalesce(r.rate_code_key, -1) as smallint)                  as rate_code_key,     -- RatecodeID rỗng -> -1 (R05)
    cast(coalesce(p.payment_type_key, -1) as smallint)               as payment_type_key,
    c.passenger_key,                                                                       -- passenger rỗng -> -1 (R04)
    c.distance_band_key,
    c.source_file,
    c.source_row_no,
    cast(c.pickup_datetime as datetime2(0))                          as pickup_datetime,
    cast(c.dropoff_datetime as datetime2(0))                         as dropoff_datetime,
    -- độ đo
    c.passenger_count, c.trip_distance, c.trip_duration_sec, c.trip_speed_mph,
    c.fare_amount, c.extra, c.mta_tax, c.tip_amount, c.tolls_amount, c.improvement_surcharge,
    c.congestion_surcharge, c.airport_fee, c.total_amount, c.amount_gap,
    -- cờ
    c.is_pickup_in_scope, c.is_dropoff_in_scope, c.is_passenger_recorded,
    c.is_k09_eligible, c.is_k10_eligible, c.is_k11_eligible, c.is_k12_eligible,
    -- kiểm toán
    cast({{ var('etl_run_id') }} as int)                             as etl_run_id,
    cast(sysdatetime() as datetime2(0))                              as load_date
from c
cross join mx
left join {{ ref('dim_location') }} pu on pu.location_id = c.pu_location_id
                                      and c.pickup_date between pu.effective_date and pu.expiry_date
left join {{ ref('dim_location') }} dl on dl.location_id = c.do_location_id
                                      and c.dropoff_date between dl.effective_date and dl.expiry_date
left join {{ ref('dim_vendor') }} v on v.vendor_id = c.vendor_id
left join {{ ref('dim_rate_code') }} r on r.rate_code_id = c.rate_code_id
left join {{ ref('dim_payment_type') }} p on p.payment_type_id = c.payment_type_id
