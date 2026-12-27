{# Dùng đúng tên schema khai báo (dbo, snap, seed), không ghép thêm tiền tố như mặc định của dbt #}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}{{ target.schema }}{%- else -%}{{ custom_schema_name | trim }}{%- endif -%}
{%- endmacro %}


{#
  Khóa đại diện ổn định qua các lần chạy (báo cáo GĐ2, mục 3.3.5 – key management):
    - dòng đã có trong bảng chiều: giữ nguyên khóa cũ
    - dòng mới: khóa = khóa lớn nhất hiện có + ROW_NUMBER
    - thành viên Unknown: khóa = -1
  Dùng trong model incremental, với CTE "src" (dữ liệu nguồn), "e" (dòng hiện có), "mx" (khóa lớn nhất).
#}
{% macro existing_rows(key_col, nk_cols) %}
    {%- set nks = nk_cols | reject('equalto', key_col) | list -%}
    {% if is_incremental() %}
        select {{ key_col }}, etl_run_id{% for c in nks %}, {{ c }}{% endfor %} from {{ this }}
    {% else %}
        select cast(null as int) as {{ key_col }}, cast(null as int) as etl_run_id
        {% for c in nks %}, cast(null as sql_variant) as {{ c }}{% endfor %}
        where 1 = 0
    {% endif %}
{% endmacro %}

{% macro max_key(key_col) %}
    {% if is_incremental() %}
        select coalesce(max({{ key_col }}), 0) as max_key from {{ this }} where {{ key_col }} > 0
    {% else %}
        select cast(0 as bigint) as max_key
    {% endif %}
{% endmacro %}

{% macro surrogate_key(key_col, unknown_cond, order_by) %}
    case
        when {{ unknown_cond }} then -1
        when e.{{ key_col }} is not null then e.{{ key_col }}
        else mx.max_key + row_number() over (
                 partition by case when e.{{ key_col }} is null and not ({{ unknown_cond }}) then 1 else 0 end
                 order by {{ order_by }})
    end
{% endmacro %}

{% macro join_existing(nk_cols) %}
    left join e on {% for c in nk_cols %}{% if not loop.first %} and {% endif %}e.{{ c }} = src.{{ c }}{% endfor %}
{% endmacro %}

{# Cột kiểm toán của bảng chiều #}
{% macro dim_audit_columns() %}
    cast(coalesce(e.etl_run_id, {{ var('etl_run_id') }}) as int) as etl_run_id,
    cast({{ var('etl_run_id') }} as int)                        as updated_run_id,
    cast(sysdatetime() as datetime2(0))                         as load_date
{% endmacro %}

{# Khóa ngày dạng yyyymmdd; ngoài phạm vi DIM_DATE (31/12/2022 – 01/01/2025) -> -1 #}
{% macro date_key(ts) %}
    case when cast({{ ts }} as date) between '2022-12-31' and '2025-01-01'
         then year({{ ts }}) * 10000 + month({{ ts }}) * 100 + day({{ ts }}) else -1 end
{% endmacro %}
