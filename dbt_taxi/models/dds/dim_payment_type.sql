{#
  DF09 – DIM_PAYMENT_TYPE (báo cáo GĐ2, mục 3.3.3). SCD1: MERGE theo payment_type_id.
  is_tip_recorded = 1 chỉ cho mã 1 (Credit card) – điều kiện của K12. Unknown = -1.
#}
{{ config(materialized='incremental', alias='DIM_PAYMENT_TYPE', incremental_strategy='merge', unique_key='payment_type_id') }}

with src as (
    select cast(payment_type_id as smallint) as payment_type_id, cast(payment_type_name as nvarchar(30)) as payment_type_name,
           cast(payment_group as nvarchar(30)) as payment_group, cast(is_tip_recorded as tinyint) as is_tip_recorded
    from {{ ref('payment_type') }}
    union all
    select distinct cast(t.payment_type_id as smallint), N'Mã ' + cast(t.payment_type_id as nvarchar(10)),
           N'Khác', cast(0 as tinyint)
    from {{ ref('trip_clean') }} t
    where t.payment_type_id is not null and t.payment_type_id not in (select payment_type_id from {{ ref('payment_type') }})
    union all
    select cast(-1 as smallint), N'Unknown', N'Không xác định', cast(0 as tinyint)
),
e  as ({{ existing_rows('payment_type_key', ['payment_type_id']) }}),
mx as ({{ max_key('payment_type_key') }})

select
    cast({{ surrogate_key('payment_type_key', 'src.payment_type_id = -1', 'src.payment_type_id') }} as smallint) as payment_type_key,
    src.payment_type_id, src.payment_type_name, src.payment_group, src.is_tip_recorded,
    {{ dim_audit_columns() }}
from src cross join mx
{{ join_existing(['payment_type_id']) }}
