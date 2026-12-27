-- Cảnh báo (W): khóa -1 ngoài các trường hợp đã dự kiến (passenger R04, rate code R05, ngày trả R06).
{{ config(severity='warn') }}
select source_file, source_row_no
from {{ ref('fact_trip') }}
where source_file = '{{ var("batch_file") }}'
  and -1 in (pickup_date_key, pickup_hour_key, dropoff_hour_key, pu_location_key, do_location_key,
             vendor_key, payment_type_key, distance_band_key)
