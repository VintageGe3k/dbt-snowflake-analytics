-- Financial reconciliation: total net plan paid in the claims fact must equal
-- the sum of every paid and reversal transaction the PBM sent (reversals
-- carry negative amounts), to the cent. If this fails, the netting logic is
-- double-counting or dropping money, and every PMPM number is wrong.

with ledger as (

    select sum(plan_paid) as amount
    from {{ ref('stg_pbm__pharmacy_claims') }}
    where transaction_type in ('paid', 'reversed')

),

fact as (

    select sum(net_plan_paid) as amount
    from {{ ref('fct_pharmacy_claims') }}

)

select
    ledger.amount   as pbm_ledger_plan_paid,
    fact.amount     as fact_net_plan_paid,
    ledger.amount - fact.amount as difference
from ledger cross join fact
where ledger.amount != fact.amount
