-- Grain: one row per member x adherence measure x measurement year.
--
-- Proportion of Days Covered (PDC), the method behind the CMS Medicare
-- Part D Star Ratings adherence measures (PDC-STA, PDC-RASA, PDC-DR):
--
--   PDC = distinct days covered by medication / days in the treatment period
--
--   treatment period  = first fill in the year -> end of year
--                       (or end of the member's coverage, if earlier)
--   denominator       = members with 2+ fills on different dates, whose
--                       first fill is at least 91 days before period end
--   adherent          = PDC >= 0.8
--   PDC-DR excludes members using insulin that year
--
-- Simplification vs. the full PQA specification: overlapping fills of the
-- same drug are not shifted forward, and hospice/ESRD exclusions are not
-- applied (that data isn't in this dataset).

with claims as (

    select
        claims.member_id,
        claims.plan_id,
        claims.fill_date,
        claims.days_supply,
        claims.therapeutic_class,
        drugs.adherence_measure_id                              as measure_id,
        extract(year from claims.fill_date)                     as measurement_year
    from {{ ref('fct_pharmacy_claims') }} as claims
    left join {{ ref('dim_drugs') }} as drugs using (ndc11)
    where not claims.is_reversed
      and claims.fill_date between cast('{{ var("analysis_start_date") }}' as date)
                               and cast('{{ var("analysis_end_date") }}' as date)

),

measure_fills as (

    select * from claims where measure_id is not null

),

insulin_users as (

    select distinct member_id, measurement_year
    from claims
    where therapeutic_class = 'insulin'

),

member_measure_year as (

    select
        member_id,
        measure_id,
        measurement_year,
        min(fill_date)              as first_fill_date,
        count(*)                    as fills,
        count(distinct fill_date)   as distinct_fill_dates,
        sum(days_supply)            as total_days_supply,
        max(plan_id)                as claim_plan_id
    from measure_fills
    group by 1, 2, 3

),

spans as (

    select * from {{ ref('fct_eligibility_spans') }}

),

treatment_periods as (

    select
        m.*,
        coalesce(spans.plan_id, m.claim_plan_id)                as plan_id,
        least(
            cast(cast(m.measurement_year as varchar) || '-12-31' as date),
            cast('{{ var("analysis_end_date") }}' as date),
            coalesce(spans.span_end_date, cast('9999-12-31' as date))
        )                                                       as period_end_date
    from member_measure_year as m
    left join spans
        on m.member_id = spans.member_id
       and m.first_fill_date between spans.span_start_date and spans.span_end_date

),

days_covered as (

    select
        t.member_id,
        t.measure_id,
        t.measurement_year,
        count(distinct d.date_day)                              as days_covered
    from treatment_periods as t
    inner join measure_fills as f
        on f.member_id = t.member_id
       and f.measure_id = t.measure_id
       and f.measurement_year = t.measurement_year
    inner join {{ ref('dim_date') }} as d
        on d.date_day between f.fill_date
                          and {{ dbt.dateadd('day', 'f.days_supply - 1', 'f.fill_date') }}
       and d.date_day <= t.period_end_date
    group by 1, 2, 3

),

scored as (

    select
        t.member_id || '|' || t.measure_id || '|' || cast(t.measurement_year as varchar)
                                                                as adherence_id,
        t.member_id,
        t.plan_id,
        t.measure_id,
        t.measurement_year,
        t.first_fill_date,
        t.period_end_date,
        t.fills,
        t.distinct_fill_dates,
        t.total_days_supply,
        {{ dbt.datediff('t.first_fill_date', 't.period_end_date', 'day') }} + 1
                                                                as treatment_days,
        coalesce(dc.days_covered, 0)                            as days_covered,
        (t.measure_id = 'PDC-DR' and iu.member_id is not null)  as is_excluded_insulin_user
    from treatment_periods as t
    left join days_covered as dc
        on t.member_id = dc.member_id
       and t.measure_id = dc.measure_id
       and t.measurement_year = dc.measurement_year
    left join insulin_users as iu
        on t.member_id = iu.member_id
       and t.measurement_year = iu.measurement_year

)

select
    *,
    round(1.0 * days_covered / treatment_days, 4)               as pdc,
    distinct_fill_dates >= 2
        and treatment_days >= 91
        and not is_excluded_insulin_user                        as is_in_denominator,
    distinct_fill_dates >= 2
        and treatment_days >= 91
        and not is_excluded_insulin_user
        and 1.0 * days_covered / treatment_days >= {{ var('pdc_adherence_threshold') }}
                                                                as is_adherent
from scored
