-- Đối soát lô (báo cáo GĐ2, Bảng 5.2): FACT_TRIP của tệp đang nạp phải có cùng số dòng, cùng K01, K06, K07, amount_gap
-- với trip_clean. Test trả về dòng nào = có lệch = FAIL.
with f as (
    select count(*) as n, sum(cast(is_pickup_in_scope as int)) as k01, sum(cast(is_dropoff_in_scope as int)) as k06,
           sum(case when is_pickup_in_scope = 1 then total_amount end) as k07, sum(amount_gap) as gap
    from {{ ref('fact_trip') }}
    where source_file = '{{ var("batch_file") }}'
),
c as (
    select count(*) as n, sum(cast(is_pickup_in_scope as int)) as k01, sum(cast(is_dropoff_in_scope as int)) as k06,
           sum(case when is_pickup_in_scope = 1 then total_amount end) as k07, sum(amount_gap) as gap
    from {{ ref('trip_clean') }}
)
select f.*, c.n as clean_n, c.k01 as clean_k01, c.k06 as clean_k06, c.k07 as clean_k07, c.gap as clean_gap
from f cross join c
where f.n <> c.n or f.k01 <> c.k01 or f.k06 <> c.k06 or coalesce(f.k07, 0) <> coalesce(c.k07, 0) or f.gap <> c.gap
