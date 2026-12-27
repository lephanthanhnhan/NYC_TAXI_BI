{#
  DF07 – DIM_VENDOR (báo cáo GĐ2, mục 3.3.3). SCD1: MERGE theo vendor_id, ghi đè tên.
  Nguồn: seed vendor (Data Dictionary) + mã xuất hiện trong lô chưa có trong danh mục; Unknown = -1.
#}
{{ config(materialized='incremental', alias='DIM_VENDOR', incremental_strategy='merge', unique_key='vendor_id') }}

with src as (
    select cast(vendor_id as smallint) as vendor_id, cast(vendor_name as nvarchar(60)) as vendor_name,
           cast(vendor_short as nvarchar(20)) as vendor_short
    from {{ ref('vendor') }}
    union all
    select distinct cast(t.vendor_id as smallint), N'Mã ' + cast(t.vendor_id as nvarchar(10)) + N' (chưa có trong Data Dictionary)',
           N'Mã ' + cast(t.vendor_id as nvarchar(10))
    from {{ ref('trip_clean') }} t
    where t.vendor_id is not null and t.vendor_id not in (select vendor_id from {{ ref('vendor') }})
    union all
    select cast(-1 as smallint), N'Unknown', N'Unknown'
),
e  as ({{ existing_rows('vendor_key', ['vendor_id']) }}),
mx as ({{ max_key('vendor_key') }})

select
    cast({{ surrogate_key('vendor_key', 'src.vendor_id = -1', 'src.vendor_id') }} as smallint) as vendor_key,
    src.vendor_id, src.vendor_name, src.vendor_short,
    {{ dim_audit_columns() }}
from src cross join mx
{{ join_existing(['vendor_id']) }}
