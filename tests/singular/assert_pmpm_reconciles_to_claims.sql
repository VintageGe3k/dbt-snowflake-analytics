-- The PMPM report must account for every dollar of claims paid for members
-- with coverage that month. Claims paid outside eligibility (retro-terms)
-- have no member month, so they are excluded on both sides and tracked
-- separately via fct_pharmacy_claims.is_paid_outside_eligibility.

with report as (

    select sum(plan_paid) as amount
    from {{ ref('fct_plan_monthly_pmpm') }}

),

claims as (

    select sum(c.net_plan_paid) as amount
    from {{ ref('fct_pharmacy_claims') }} as c
    where c.fill_date between cast('{{ var("analysis_start_date") }}' as date)
                          and cast('{{ var("analysis_end_date") }}' as date)
      and exists (
          select 1 from {{ ref('fct_member_months') }} as mm
          where mm.plan_id = c.plan_id
            and mm.month_start_date = c.fill_month
      )

)

select report.amount as report_amount, claims.amount as claims_amount
from report cross join claims
where abs(report.amount - claims.amount) > 0.01
