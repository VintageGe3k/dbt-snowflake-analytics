-- Grain: one row per therapeutic class per month, across all plans.
-- Built to answer the question every pharmacy director is asking: how fast
-- is GLP-1 spend growing, and what did the July 2025 prior-auth change do?

with claims as (

    select * from {{ ref('fct_pharmacy_claims') }}

),

total_member_months as (

    select month_start_date, count(*) as member_months
    from {{ ref('fct_member_months') }}
    group by 1

),

by_class as (

    select
        therapeutic_class,
        fill_month,
        count(distinct case when net_script_count = 1 then member_id end)   as utilizers,
        sum(net_script_count)                                               as scripts,
        sum(net_plan_paid)                                                  as plan_paid,
        sum(net_member_paid)                                                as member_paid
    from claims
    group by 1, 2

)

select
    by_class.therapeutic_class || '|' || cast(by_class.fill_month as varchar) as class_month_id,
    by_class.therapeutic_class,
    by_class.fill_month                                         as month_start_date,
    by_class.utilizers,
    by_class.scripts,
    by_class.plan_paid,
    by_class.member_paid,
    total_member_months.member_months,
    round(by_class.plan_paid / total_member_months.member_months, 2) as plan_paid_pmpm,
    round(1000.0 * by_class.utilizers / total_member_months.member_months, 2)
                                                                as utilizers_per_1000_members
from by_class
inner join total_member_months
    on by_class.fill_month = total_member_months.month_start_date
