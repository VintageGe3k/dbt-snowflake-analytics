-- Grain: one row per continuous coverage span (member x plan x island).

with spans as (

    select * from {{ ref('int_eligibility__merged_spans') }}

),

plans as (

    select * from {{ ref('plans') }}

)

select
    spans.eligibility_span_id,
    spans.member_id,
    spans.plan_id,
    plans.line_of_business,
    spans.span_start_date,
    spans.span_end_date,
    spans.span_end_date = cast('9999-12-31' as date)        as is_active,
    {{ dbt.datediff('spans.span_start_date',
        "least(spans.span_end_date, cast('" ~ var('analysis_end_date') ~ "' as date))",
        'day') }} + 1                                       as span_length_days,
    spans.source_records_merged
from spans
left join plans using (plan_id)
