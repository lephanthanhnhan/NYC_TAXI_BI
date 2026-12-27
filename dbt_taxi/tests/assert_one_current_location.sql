-- SCD2: mỗi LocationID có đúng một phiên bản is_current = 1; đủ 265 khu vực của Taxi Zone Lookup.
select location_id, sum(cast(is_current as int)) as so_phien_ban_hien_hanh
from {{ ref('dim_location') }}
where location_id > 0
group by location_id
having sum(cast(is_current as int)) <> 1
union all
select -999, count(distinct location_id) from {{ ref('dim_location') }} where location_id > 0
having count(distinct location_id) <> 265
