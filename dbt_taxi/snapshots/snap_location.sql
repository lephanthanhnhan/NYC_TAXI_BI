{#
  SCD loại 2 cho khu vực (báo cáo GĐ2, mục 3.3.5): khi borough hoặc service_zone của một LocationID đổi,
  dbt đóng phiên bản cũ (dbt_valid_to) và thêm phiên bản mới.
#}
{% snapshot snap_location %}
{{
    config(
        unique_key='location_id',
        strategy='check',
        check_cols=['borough', 'service_zone']
    )
}}
select * from {{ ref('location_current') }}
{% endsnapshot %}
