-- One row per claim transaction (paid, reversed or rejected).

with source as (

    select * from {{ source('pbm', 'pharmacy_claims') }}

),

-- the PBM occasionally re-transmits a claim; keep one copy per claim_id
deduplicated as (

    select *
    from source
    qualify row_number() over (partition by claim_id order by _loaded_at desc) = 1

)

select
    trim(claim_id)                                      as claim_id,
    nullif(trim(reversal_of_claim_id), '')              as reversal_of_claim_id,
    upper(trim(member_id))                              as member_id,
    upper(trim(plan_id))                                as plan_id,
    {{ normalize_ndc('ndc') }}                          as ndc11,
    trim(ndc)                                           as ndc_as_received,
    trim(pharmacy_npi)                                  as pharmacy_npi,
    {{ parse_yyyymmdd('fill_date') }}                   as fill_date,
    cast(days_supply as integer)                        as days_supply,
    cast(quantity as decimal(12, 3))                    as quantity,

    -- map full values explicitly: "Reversed" and "Rejected" share a first
    -- letter, so shortcuts like left(status, 1) silently misclassify them
    case upper(trim(claim_status))
        when 'P' then 'paid'
        when 'PAID' then 'paid'
        when 'R' then 'reversed'
        when 'REVERSED' then 'reversed'
        when 'X' then 'rejected'
        when 'REJECTED' then 'rejected'
    end                                                 as transaction_type,
    nullif(trim(reject_code), '')                       as reject_code,

    {{ parse_money('ingredient_cost') }}                as ingredient_cost,
    {{ parse_money('dispensing_fee') }}                 as dispensing_fee,
    {{ parse_money('member_paid') }}                    as member_paid,
    {{ parse_money('plan_paid') }}                      as plan_paid,
    {{ parse_money('ingredient_cost') }}
        + {{ parse_money('dispensing_fee') }}           as gross_cost,

    cast(adjudicated_at as timestamp)                   as adjudicated_at

from deduplicated
