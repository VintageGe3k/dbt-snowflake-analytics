-- Grain: one row per plan x adherence measure x measurement year.
-- The number a Medicare Star Ratings team watches: share of eligible
-- members who were adherent (PDC >= 0.8).

select
    plan_id || '|' || measure_id || '|' || cast(measurement_year as varchar)  as plan_measure_year_id,
    plan_id,
    measure_id,
    measurement_year,
    sum(case when is_in_denominator then 1 else 0 end)                  as denominator,
    sum(case when is_adherent then 1 else 0 end)                        as numerator,
    round(1.0 * sum(case when is_adherent then 1 else 0 end)
        / nullif(sum(case when is_in_denominator then 1 else 0 end), 0), 4)
                                                                        as adherence_rate,
    round(avg(case when is_in_denominator then pdc end), 4)             as average_pdc,
    sum(case when is_excluded_insulin_user then 1 else 0 end)           as excluded_insulin_users
from {{ ref('fct_medication_adherence') }}
group by plan_id, measure_id, measurement_year
