{#
  View theo vai trò (báo cáo GĐ2, mục 4.3): Khu vực đón (FACT_TRIP.pu_location_key).
  Dùng chung dữ liệu của bảng chiều, không sao chép; công cụ BI nối mỗi vai trò với một view riêng.
#}
{{ config(materialized='view') }}
select * from {{ ref('dim_location') }}
