-- DIM_DATE: đủ 733 ngày liên tục 31/12/2022 – 01/01/2025, trong đó 731 ngày is_in_scope = 1.
select count(*) as so_ngay, sum(cast(is_in_scope as int)) as trong_pham_vi, min(full_date) as dau, max(full_date) as cuoi
from {{ ref('dim_date') }}
where date_key > 0
having count(*) <> 733 or sum(cast(is_in_scope as int)) <> 731
    or min(full_date) <> '2022-12-31' or max(full_date) <> '2025-01-01'
