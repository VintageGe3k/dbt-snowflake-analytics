-- Grain: one row per rejected claim, with the reject reason and whether the
-- member got the drug within 30 days anyway (e.g. after prior auth approval).
-- An unresolved rejection is a member who walked away without their medication.

with rejections as (

    select *
    from {{ ref('stg_pbm__pharmacy_claims') }}
    where transaction_type = 'rejected'

),

paid as (

    select member_id, ndc11, fill_date
    from {{ ref('int_claims__net_of_reversals') }}
    where not is_reversed

),

reject_codes as (

    select * from {{ ref('reject_codes') }}

),

drugs as (

    select ndc11, generic_name, therapeutic_class, is_glp1 from {{ ref('dim_drugs') }}

),

resolution as (

    select
        rejections.claim_id,
        min(paid.fill_date) as next_paid_fill_date
    from rejections
    inner join paid
        on paid.member_id = rejections.member_id
       and paid.ndc11 = rejections.ndc11
       and paid.fill_date between rejections.fill_date
                              and {{ dbt.dateadd('day', 30, 'rejections.fill_date') }}
    group by rejections.claim_id

)

select
    rejections.claim_id,
    rejections.member_id,
    rejections.plan_id,
    rejections.ndc11,
    drugs.generic_name,
    drugs.therapeutic_class,
    drugs.is_glp1,
    rejections.pharmacy_npi,
    rejections.fill_date                                    as attempted_fill_date,
    cast({{ dbt.date_trunc('month', 'rejections.fill_date') }} as date) as attempted_month,
    rejections.reject_code,
    reject_codes.reject_reason,
    reject_codes.reject_category,
    resolution.next_paid_fill_date,
    resolution.next_paid_fill_date is not null              as is_resolved_within_30_days,
    {{ dbt.datediff('rejections.fill_date', 'resolution.next_paid_fill_date', 'day') }}
                                                            as days_to_resolution
from rejections
left join resolution using (claim_id)
left join reject_codes using (reject_code)
left join drugs using (ndc11)
