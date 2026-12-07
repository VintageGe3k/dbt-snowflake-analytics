-- Grain: one row per member per month of coverage.
-- Member months are the denominator for every per-member-per-month (PMPM)
-- metric. A member counts for a month if covered on the first day of it,
-- a common payer convention.

with months as (

    select month_start_date
    from {{ ref('dim_date') }}
    where is_month_start
      and date_day between cast('{{ var("analysis_start_date") }}' as date)
                       and cast('{{ var("analysis_end_date") }}' as date)

),

spans as (

    select * from {{ ref('fct_eligibility_spans') }}

)

select
    spans.member_id || '|' || cast(months.month_start_date as varchar)  as member_month_id,
    spans.member_id,
    months.month_start_date,
    spans.plan_id,
    spans.line_of_business,
    spans.eligibility_span_id
from spans
inner join months
    on months.month_start_date between spans.span_start_date and spans.span_end_date
