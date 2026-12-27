-- FACT_ZONE_HOURLY phải khớp FACT_TRIP trên các ngày của lô: tổng lượt đón = K01, tổng lượt trả = K06, tổng tiền = K07.
with d as (
    select pickup_date_key as dk from {{ ref('trip_clean') }} where is_pickup_in_scope = 1
    union
    select dropoff_date_key from {{ ref('trip_clean') }} where is_dropoff_in_scope = 1
),
s as (
    select sum(cast(z.pickup_count as bigint)) as pk, sum(cast(z.dropoff_count as bigint)) as dr, sum(z.total_amount_sum) as amt
    from {{ ref('fact_zone_hourly') }} z join d on d.dk = z.date_key
),
fp as (
    select count_big(*) as pk, sum(f.total_amount) as amt
    from {{ ref('fact_trip') }} f join d on d.dk = f.pickup_date_key
    where f.is_pickup_in_scope = 1
),
fd as (
    select count_big(*) as dr
    from {{ ref('fact_trip') }} f join d on d.dk = f.dropoff_date_key
    where f.is_dropoff_in_scope = 1
)
select s.pk, fp.pk as fact_pk, s.dr, fd.dr as fact_dr, s.amt, fp.amt as fact_amt
from s cross join fp cross join fd
where s.pk <> fp.pk or s.dr <> fd.dr or s.amt <> fp.amt
