{{
    config(
        materialized='incremental',
        unique_key='claim_id',
        on_schema_change='append_new_columns'
    )
}}

-- Grain: one row per original paid pharmacy claim, net of reversals.
--
-- Why incremental with a lookback on last_activity_at instead of fill_date:
-- a reversal can arrive weeks after the claim was paid. Filtering on
-- fill_date would never revisit the original row, and the claim would stay
-- counted as paid forever. Using the latest activity on the claim, and
-- merging on claim_id, picks the reversal up and updates the row in place.

with claims as (

    select * from {{ ref('int_claims__net_of_reversals') }}

    {% if is_incremental() %}
    where last_activity_at >= (
        select {{ dbt.dateadd('day', -var('claims_lookback_days'), 'max(last_activity_at)') }}
        from {{ this }}
    )
    {% endif %}

),

drugs as (

    select * from {{ ref('dim_drugs') }}

),

-- point-in-time join: the formulary entry in force on the fill date
formulary as (

    select * from {{ ref('stg_pbm__formulary') }}

),

spans as (

    select member_id, plan_id, span_start_date, span_end_date
    from {{ ref('fct_eligibility_spans') }}

)

select
    claims.claim_id,
    claims.member_id,
    claims.plan_id,
    claims.ndc11,
    claims.ndc_as_received,
    claims.pharmacy_npi,
    claims.fill_date,
    cast({{ dbt.date_trunc('month', 'claims.fill_date') }} as date)   as fill_month,
    claims.days_supply,
    claims.quantity,
    claims.adjudicated_at,
    claims.reversed_at,
    claims.last_activity_at,
    claims.is_reversed,

    drugs.generic_name,
    drugs.therapeutic_class,
    drugs.is_generic,
    drugs.is_specialty,
    drugs.is_glp1,
    formulary.formulary_tier,
    formulary.requires_prior_auth,

    -- retroactive termination: the PBM paid while the member looked covered,
    -- then enrollment back-dated the termination. Recoverable from the PBM.
    not exists (
        select 1 from spans
        where spans.member_id = claims.member_id
          and spans.plan_id = claims.plan_id
          and claims.fill_date between spans.span_start_date and spans.span_end_date
    )                                                                   as is_paid_outside_eligibility,

    claims.gross_cost,
    claims.member_paid,
    claims.plan_paid,
    claims.net_gross_cost,
    claims.net_member_paid,
    claims.net_plan_paid,
    claims.net_script_count

from claims
left join drugs using (ndc11)
left join formulary
    on claims.plan_id = formulary.plan_id
   and claims.ndc11 = formulary.ndc11
   and claims.fill_date between formulary.effective_from and formulary.effective_to
