-- One row per original paid claim, with any later reversal applied.
-- Reversals are separate transactions that point back at the claim they
-- cancel and can arrive weeks later. Netting them here means every
-- downstream model counts a reversed claim as zero, not as a paid script.

with transactions as (

    select * from {{ ref('stg_pbm__pharmacy_claims') }}

),

paid as (

    select * from transactions where transaction_type = 'paid'

),

reversals as (

    select
        reversal_of_claim_id    as claim_id,
        max(adjudicated_at)     as reversed_at,
        count(*)                as reversal_count
    from transactions
    where transaction_type = 'reversed'
    group by reversal_of_claim_id

)

select
    paid.claim_id,
    paid.member_id,
    paid.plan_id,
    paid.ndc11,
    paid.ndc_as_received,
    paid.pharmacy_npi,
    paid.fill_date,
    paid.days_supply,
    paid.quantity,
    paid.adjudicated_at,
    reversals.reversed_at,
    reversals.claim_id is not null                          as is_reversed,

    -- last time anything happened to this claim; drives the incremental fact
    coalesce(reversals.reversed_at, paid.adjudicated_at)    as last_activity_at,

    paid.ingredient_cost,
    paid.dispensing_fee,
    paid.gross_cost,
    paid.member_paid,
    paid.plan_paid,

    case when reversals.claim_id is null then paid.gross_cost  else 0 end as net_gross_cost,
    case when reversals.claim_id is null then paid.member_paid else 0 end as net_member_paid,
    case when reversals.claim_id is null then paid.plan_paid   else 0 end as net_plan_paid,
    case when reversals.claim_id is null then 1 else 0 end                as net_script_count

from paid
left join reversals on paid.claim_id = reversals.claim_id
