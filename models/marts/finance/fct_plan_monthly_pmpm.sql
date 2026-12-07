-- Grain: one row per plan per month.
-- The headline pharmacy cost report: per-member-per-month (PMPM) cost,
-- utilization and generic dispensing rate. Member months are the
-- denominator, so a month with members but no claims still appears.

with member_months as (

    select
        plan_id,
        month_start_date,
        count(*) as member_months
    from {{ ref('fct_member_months') }}
    group by 1, 2

),

claims as (

    select
        plan_id,
        fill_month,
        sum(net_script_count)                                                   as scripts,
        -- 90-day fills count as 3 scripts in industry "adjusted script" counts
        sum(net_script_count * case when days_supply >= 84 then 3 else 1 end)  as adjusted_scripts,
        sum(case when is_generic then net_script_count else 0 end)              as generic_scripts,
        sum(net_gross_cost)                                                     as gross_cost,
        sum(net_plan_paid)                                                      as plan_paid,
        sum(net_member_paid)                                                    as member_paid,
        sum(case when is_specialty then net_plan_paid else 0 end)               as specialty_plan_paid,
        sum(case when is_glp1 then net_plan_paid else 0 end)                    as glp1_plan_paid
    from {{ ref('fct_pharmacy_claims') }}
    group by 1, 2

),

plans as (

    select * from {{ ref('plans') }}

)

select
    member_months.plan_id || '|' || cast(member_months.month_start_date as varchar) as plan_month_id,
    member_months.plan_id,
    plans.line_of_business,
    member_months.month_start_date,
    member_months.member_months,

    coalesce(claims.scripts, 0)                         as scripts,
    coalesce(claims.adjusted_scripts, 0)                as adjusted_scripts,
    coalesce(claims.gross_cost, 0)                      as gross_cost,
    coalesce(claims.plan_paid, 0)                       as plan_paid,
    coalesce(claims.member_paid, 0)                     as member_paid,
    coalesce(claims.specialty_plan_paid, 0)             as specialty_plan_paid,
    coalesce(claims.glp1_plan_paid, 0)                  as glp1_plan_paid,

    round(coalesce(claims.plan_paid, 0) / member_months.member_months, 2)          as plan_paid_pmpm,
    round(coalesce(claims.glp1_plan_paid, 0) / member_months.member_months, 2)     as glp1_plan_paid_pmpm,
    round(1000.0 * 12 * coalesce(claims.adjusted_scripts, 0) / member_months.member_months, 1)
                                                        as adjusted_scripts_per_1000_per_year,
    round(1.0 * claims.generic_scripts / nullif(claims.scripts, 0), 4)              as generic_dispensing_rate,
    round(claims.member_paid / nullif(claims.gross_cost, 0), 4)                     as member_cost_share

from member_months
left join claims
    on member_months.plan_id = claims.plan_id
   and member_months.month_start_date = claims.fill_month
left join plans
    on member_months.plan_id = plans.plan_id
