{#
  DF08 – DIM_RATE_CODE (báo cáo GĐ2, mục 3.3.3). SCD1: MERGE theo rate_code_id.
  Mã 99 (Null/unknown) và thành viên "Thiếu mã" (RatecodeID rỗng, R05; rate_code_id = -1, khóa -1) là hai thành viên khác nhau.
#}
{{ config(materialized='incremental', alias='DIM_RATE_CODE', incremental_strategy='merge', unique_key='rate_code_id') }}

with src as (
    select cast(rate_code_id as smallint) as rate_code_id, cast(rate_code_name as nvarchar(40)) as rate_code_name,
           cast(0 as tinyint) as is_missing
    from {{ ref('rate_code') }}
    union all
    select distinct cast(t.rate_code_id as smallint), N'Mã ' + cast(t.rate_code_id as nvarchar(10)) + N' (chưa có trong Data Dictionary)',
           cast(0 as tinyint)
    from {{ ref('trip_clean') }} t
    where t.rate_code_id is not null and t.rate_code_id not in (select rate_code_id from {{ ref('rate_code') }})
    union all
    select cast(-1 as smallint), N'Thiếu mã (NULL)', cast(1 as tinyint)
),
e  as ({{ existing_rows('rate_code_key', ['rate_code_id']) }}),
mx as ({{ max_key('rate_code_key') }})

select
    cast({{ surrogate_key('rate_code_key', 'src.rate_code_id = -1', 'src.rate_code_id') }} as smallint) as rate_code_key,
    src.rate_code_id, src.rate_code_name, src.is_missing,
    {{ dim_audit_columns() }}
from src cross join mx
{{ join_existing(['rate_code_id']) }}
